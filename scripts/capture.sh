#!/usr/bin/env bash
# Capture orchestrator — drives the baseline / flag-on / observation /
# flag-off / trailing window for one scenario and writes the result to
# captures/<scenario-id>/<capture-id>/.
#
# Usage:
#   scripts/capture.sh <scenario-id>
#
# Reads scenarios/<scenario-id>.yaml; that file declares the flag,
# variant, window durations, expected signals, and ground-truth issue
# description.

source "$(dirname "$0")/lib.sh"

require_tools yq jq curl

scenario_id="${1:-}"
[[ -n "$scenario_id" ]] || err "Usage: $0 <scenario-id>"

scenario_file="$SCENARIOS_DIR/$scenario_id.yaml"
[[ -f "$scenario_file" ]] || err "Scenario file not found: $scenario_file"

# ── Load scenario definition ──────────────────────────────────
flag=$(yq -r '.flag' "$scenario_file")
variant=$(yq -r '.variant' "$scenario_file")
baseline=$(yq -r '.baseline_window // "5m"' "$scenario_file")
observe=$(yq -r '.observation_window // "10m"' "$scenario_file")
trailing=$(yq -r '.trailing_window // "1m"' "$scenario_file")

baseline_s=$(duration_to_seconds "$baseline")
observe_s=$(duration_to_seconds "$observe")
trailing_s=$(duration_to_seconds "$trailing")

# ── Set up capture directory ──────────────────────────────────
capture_id=$(new_capture_id)
out_dir="$CAPTURES_DIR/$scenario_id/$capture_id"
mkdir -p "$out_dir/data/traces" "$out_dir/data/logs" "$out_dir/data/metrics" \
         "$out_dir/data/configs" "$out_dir/context" "$out_dir/issue"

log "Scenario: $scenario_id"
log "Capture:  $capture_id"
log "Plan:     baseline=${baseline} observe=${observe} trailing=${trailing}"
log "Flag:     $flag → $variant"
log "Output:   $out_dir"

# ── Verify we start clean ────────────────────────────────────
"$REPO_ROOT/scripts/flagd-set.sh" --all-off >/dev/null
ok "All flags reset to off"

# ── Phase 1: baseline ────────────────────────────────────────
t_baseline_start=$(now_ns)
log "Phase 1/4: baseline window ($baseline)"
sleep "$baseline_s"

# ── Phase 2: flag on, observation window ─────────────────────
t_flag_on=$(now_ns)
log "Phase 2/4: flipping $flag → $variant"
"$REPO_ROOT/scripts/flagd-set.sh" "$flag" "$variant"
log "Phase 2/4: observation window ($observe)"
sleep "$observe_s"

# ── Phase 3: flag off, trailing window ───────────────────────
t_flag_off=$(now_ns)
log "Phase 3/4: flipping $flag → off"
"$REPO_ROOT/scripts/flagd-set.sh" "$flag" off
log "Phase 3/4: trailing window ($trailing)"
sleep "$trailing_s"
t_capture_end=$(now_ns)

# ── Phase 4: collect output ──────────────────────────────────
log "Phase 4/4: collecting captured data → $out_dir"

# Copy raw OTLP files. We take everything currently in $DATA_DIR — the
# capture window is large enough that rotation should not have dropped
# our window. If you run very long captures (>100 MB per signal),
# revisit this and add timestamp-based slicing.
for sig in traces logs metrics; do
  cp "$DATA_DIR/$sig.ndjson" "$out_dir/data/$sig/$sig.ndjson" 2>/dev/null \
    || warn "$sig.ndjson missing — collector may not be emitting this signal"
  # Include any rotated backup files that overlap the window.
  for rot in "$DATA_DIR/$sig"-*.ndjson; do
    [[ -e "$rot" ]] || continue
    # Only include if rotation file ctime is >= baseline start
    if (( $(stat -c %Z "$rot") * 1000000000 >= t_baseline_start )); then
      cp "$rot" "$out_dir/data/$sig/"
    fi
  done
done

# Flatten each signal into a one-record-per-line view that's grep-able
# by service name. Include rotated files copied above, since high-volume
# captures often rotate traces during the capture window.
for sig in traces logs metrics; do
  out="$out_dir/data/$sig/$sig.flat.ndjson"
  : > "$out"
  batches=0
  for sig_file in "$out_dir/data/$sig"/*.ndjson; do
    [[ -f "$sig_file" ]] || continue
    [[ "$sig_file" == "$out" ]] && continue
    "$REPO_ROOT/scripts/flatten-otlp.sh" "$sig" < "$sig_file" >> "$out"
    batches=$(( batches + $(wc -l <"$sig_file") ))
  done
  if (( batches > 0 )); then
    n=$(wc -l <"$out")
    ok "$sig: $batches batches → $n flattened records"
  else
    rm -f "$out"
  fi
done

# Snapshot configs in effect at capture time.
cp "$DEPLOY_DIR/otelcol-eval.yaml"       "$out_dir/data/configs/otelcol-eval.yaml"
cp "$DEPLOY_DIR/docker-compose.override.yaml" "$out_dir/data/configs/docker-compose.override.yaml"
[[ -f "$DEPLOY_DIR/upstream/docker-compose.yml" ]] \
  && cp "$DEPLOY_DIR/upstream/docker-compose.yml" "$out_dir/data/configs/upstream-docker-compose.yml"
[[ -f "$DEPLOY_DIR/upstream/compose.full.yaml" ]] \
  && cp "$DEPLOY_DIR/upstream/compose.full.yaml" "$out_dir/data/configs/upstream-compose.full.yaml"
[[ -f "$DEPLOY_DIR/upstream/compose.observability.yaml" ]] \
  && cp "$DEPLOY_DIR/upstream/compose.observability.yaml" "$out_dir/data/configs/upstream-compose.observability.yaml"
curl -fsS "$FLAGD_UI_URL/api/read" > "$out_dir/data/configs/flagd-state.json" 2>/dev/null \
  || warn "Could not snapshot flagd state"

# Copy withheld context (architecture, env).
cp "$CONTEXT_DIR/architecture.md" "$out_dir/context/" 2>/dev/null \
  || warn "context/architecture.md missing"
cp "$CONTEXT_DIR/env.md" "$out_dir/context/" 2>/dev/null \
  || warn "context/env.md missing"

# Render the issue/ ground truth from the scenario YAML.
yq -y '.issue' "$scenario_file" > "$out_dir/issue/description.yaml"
yq -y '{expected_signals: .expected_signals}' "$scenario_file" \
  > "$out_dir/issue/expected_signals.yaml"

# Also produce a markdown description for human grading.
{
  echo "# Ground truth — $scenario_id ($capture_id)"
  echo
  echo "## Summary"
  yq -r '.issue.summary' "$scenario_file"
  echo
  echo "## Affected services"
  yq -r '.issue.affected_services[] | "- " + .' "$scenario_file"
  echo
  echo "## Injection mechanism"
  yq -r '.issue.injection_mechanism' "$scenario_file"
  echo
  echo "## Timing"
  echo "- baseline_start_ns: $t_baseline_start"
  echo "- flag_on_ns:        $t_flag_on"
  echo "- flag_off_ns:       $t_flag_off"
  echo "- capture_end_ns:    $t_capture_end"
  echo "- baseline:          $baseline"
  echo "- observation:       $observe"
  echo "- trailing:          $trailing"
} > "$out_dir/issue/description.md"

# Stock demo has no alerting, so alerts.json is an empty array.
echo "[]" > "$out_dir/issue/alerts.json"

# Write a top-level meta.json with timing + scenario refs.
cat > "$out_dir/meta.json" <<EOF
{
  "scenario_id": "$scenario_id",
  "capture_id": "$capture_id",
  "flag": "$flag",
  "variant": "$variant",
  "windows": {
    "baseline":    "$baseline",
    "observation": "$observe",
    "trailing":    "$trailing"
  },
  "timing_ns": {
    "baseline_start": $t_baseline_start,
    "flag_on":        $t_flag_on,
    "flag_off":       $t_flag_off,
    "capture_end":    $t_capture_end
  }
}
EOF

# Generate the downstream Prep manifest after all referenced files exist.
"$REPO_ROOT/scripts/generate-manifest.sh" "$out_dir"

ok "Capture complete: $out_dir"

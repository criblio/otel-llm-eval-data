#!/usr/bin/env bash
# Pre-capture sanity check. Verifies that:
#   - docker compose is up and the collector container is running
#   - flagd-ui is reachable
#   - the collector is writing to all three eval NDJSON files
#   - the most recent traces contain spans (basic shape check)
#   - expected runtime metrics are appearing (JVM gc.duration,
#     cpu.utilization) — a missing one silently degrades certain
#     scenarios from RCA-easy to RCA-hard
#
# Exit 0 if healthy; exit non-zero with a clear message otherwise.
# Run via `make health` or directly.

source "$(dirname "$0")/lib.sh"

require_tools curl jq

log "Health check starting…"

# 1. Containers
if ! docker compose -f "$DEPLOY_DIR/upstream/docker-compose.yml" \
                    -f "$DEPLOY_DIR/docker-compose.override.yaml" \
                    ps --status running otel-collector \
                    >/dev/null 2>&1; then
  err "otel-collector container is not running — try 'make up' first"
fi
ok "Collector container running"

# 2. flagd-ui
curl -fsS "$FLAGD_UI_URL/api/read" >/dev/null 2>&1 \
  || err "flagd-ui not reachable at $FLAGD_UI_URL"
ok "flagd-ui reachable"

# 3. Output files exist + recently modified
for sig in traces logs metrics; do
  f="$DATA_DIR/$sig.ndjson"
  [[ -f "$f" ]] || err "Collector output $f does not exist"
  # File modified within the last 60 seconds
  if (( $(date +%s) - $(stat -c %Y "$f") > 60 )); then
    warn "$sig.ndjson hasn't been touched in 60s — collector may be idle"
  fi
done
ok "Eval NDJSON files present and recent"

# 4. Trace shape — at least one span in the last batch
last_batch=$(tail -n 1 "$DATA_DIR/traces.ndjson")
if ! echo "$last_batch" | jq -e '.resourceSpans[0].scopeSpans[0].spans[0]' >/dev/null; then
  err "Most recent traces batch has no spans — instrumented services may be down"
fi
ok "Trace shape looks OK"

# 5. Runtime metric emissions
declare -a expected_metrics=(
  "process.runtime.jvm.gc.duration"
  "process.runtime.jvm.cpu.utilization"
)
missing=()
recent_metrics=$(tail -n 50 "$DATA_DIR/metrics.ndjson" \
  | jq -r '.resourceMetrics[]?.scopeMetrics[]?.metrics[]?.name' \
  | sort -u)
for m in "${expected_metrics[@]}"; do
  if ! grep -qx "$m" <<<"$recent_metrics"; then
    missing+=("$m")
  fi
done

if (( ${#missing[@]} > 0 )); then
  warn "Missing expected metric(s): ${missing[*]}"
  warn "Affected scenarios may degrade from RCA-easy to RCA-hard."
  warn "See docs/scenarios.md for the per-scenario emission requirements."
else
  ok "Key runtime metrics present"
fi

ok "Healthy."

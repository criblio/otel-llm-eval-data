#!/usr/bin/env bash
# Walk every scenario in scenarios/*.yaml sequentially and capture each.
#
# Between scenarios, sleep $COOLDOWN seconds so the previous scenario's
# error signal has decayed out of the new baseline. Default is 10 min.
# Override via:
#   COOLDOWN=900 scripts/capture-all.sh        # 15 min
#
# Total wall time at defaults:
#   15 scenarios × (5m + 10m + 1m + 10m cooldown) = ~6.5 hours
#
# Skip already-captured scenarios from this run by listing them:
#   SKIP="llmInaccurateResponse imageSlowLoad" scripts/capture-all.sh

source "$(dirname "$0")/lib.sh"

COOLDOWN="${COOLDOWN:-600}"   # seconds; 10 min default
SKIP="${SKIP:-}"

# Health check before kicking off a long batch run
"$REPO_ROOT/scripts/healthcheck.sh"

scenarios=()
for f in "$SCENARIOS_DIR"/*.yaml; do
  id=$(basename "$f" .yaml)
  [[ " $SKIP " == *" $id "* ]] && { log "skip: $id"; continue; }
  scenarios+=("$id")
done

log "Will capture ${#scenarios[@]} scenarios with ${COOLDOWN}s cooldown."
log "Estimated wall time: ~$(( ${#scenarios[@]} * (16 * 60 + COOLDOWN) / 60 )) min"
log "Scenarios: ${scenarios[*]}"

started=$(date +%s)
for i in "${!scenarios[@]}"; do
  s="${scenarios[$i]}"
  log "=== [$((i+1))/${#scenarios[@]}] $s ==="
  if ! "$REPO_ROOT/scripts/capture.sh" "$s"; then
    warn "$s capture failed — continuing with next"
  fi
  if (( i < ${#scenarios[@]} - 1 )); then
    log "Cooldown: ${COOLDOWN}s"
    sleep "$COOLDOWN"
  fi
done

elapsed=$(( $(date +%s) - started ))
ok "All captures done in $((elapsed / 60))m$((elapsed % 60))s"

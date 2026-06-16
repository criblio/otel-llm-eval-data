#!/usr/bin/env bash
# Shared helpers sourced by every script in this directory.
# Not executable on its own.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DATA_DIR="${DATA_DIR:-$REPO_ROOT/data/eval}"
CAPTURES_DIR="${CAPTURES_DIR:-$REPO_ROOT/captures}"
CONTEXT_DIR="${CONTEXT_DIR:-$REPO_ROOT/context}"
SCENARIOS_DIR="${SCENARIOS_DIR:-$REPO_ROOT/scenarios}"
DEPLOY_DIR="${DEPLOY_DIR:-$REPO_ROOT/deploy}"
FLAGD_UI_URL="${FLAGD_UI_URL:-http://127.0.0.1:4000}"

# Cosmetic logging
log()  { printf '▶ %s\n' "$*"; }
warn() { printf '⚠ %s\n' "$*" >&2; }
err()  { printf '✗ %s\n' "$*" >&2; exit 1; }
ok()   { printf '✓ %s\n' "$*"; }

# Capture-id format: 2026-06-16T17-10-00Z (path-safe ISO-8601 UTC).
new_capture_id() {
  date -u +'%Y-%m-%dT%H-%M-%SZ'
}

# Convert "5m" / "30s" / "1h" to seconds for sleep.
duration_to_seconds() {
  local d="$1"
  case "$d" in
    *h) echo "$(( ${d%h} * 3600 ))" ;;
    *m) echo "$(( ${d%m} * 60 ))" ;;
    *s) echo "$(( ${d%s} ))" ;;
    *)  echo "$d" ;;  # assume already seconds
  esac
}

# Current time in nanoseconds since epoch (matches OTLP timeUnixNano).
now_ns() {
  date +%s%N
}

require_tool() {
  local tool="$1"
  command -v "$tool" >/dev/null 2>&1 || err "$tool not found (install: $tool)"
}

require_tools() {
  for t in "$@"; do require_tool "$t"; done
}

compose_file_args() {
  local upstream_dir="$DEPLOY_DIR/upstream"
  local file

  for file in \
    "$upstream_dir/docker-compose.yml" \
    "$upstream_dir/compose.full.yaml" \
    "$upstream_dir/compose.observability.yaml"
  do
    [[ -f "$file" ]] && printf '%s\0%s\0' "-f" "$file"
  done

  printf '%s\0%s\0' "-f" "$DEPLOY_DIR/docker-compose.override.yaml"
}

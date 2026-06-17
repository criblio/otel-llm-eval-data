#!/usr/bin/env bash
# Flip feature flags via flagd-ui's HTTP API.
#
# Usage:
#   scripts/flagd-set.sh --list
#   scripts/flagd-set.sh --status
#   scripts/flagd-set.sh --all-off
#   scripts/flagd-set.sh <flagName> <variant>
#
# Requires FLAGD_UI_URL (default http://127.0.0.1:4000 — that's what
# docker-compose.override.yaml exposes).
#
# Carried over from criblio/apm/scripts/flagd-set.sh — the protocol
# is upstream-stock (flagd-ui's /api/read + /api/write).

source "$(dirname "$0")/lib.sh"

require_tools curl jq

read_state() {
  curl -fsS "$FLAGD_UI_URL/api/read" 2>/dev/null \
    || err "Cannot reach flagd-ui at $FLAGD_UI_URL — is the demo up?"
}

write_state() {
  local body="$1" payload
  payload=$(jq -n --argjson data "$body" '{data: $data}')
  curl -fsS -X POST -H 'content-type: application/json' \
       -d "$payload" "$FLAGD_UI_URL/api/write" >/dev/null \
    || err "Failed to write flag state to flagd-ui"
}

list_flags() {
  read_state | jq -r '
    .flags | to_entries[] |
    "\(.key)  default=\(.value.defaultVariant)  variants=[\(.value.variants | keys | join(","))]"
  '
}

show_status() {
  read_state | jq -r '
    .flags | to_entries[] |
    select(.value.defaultVariant != "off" and .value.defaultVariant != false and .value.defaultVariant != "false") |
    "\(.key) -> \(.value.defaultVariant)"
  '
}

set_flag() {
  local flag="$1" variant="$2"
  local current
  current=$(read_state)
  # Validate the variant exists for this flag
  echo "$current" | jq -e --arg f "$flag" --arg v "$variant" \
    '.flags[$f].variants | has($v)' >/dev/null \
    || err "Unknown variant '$variant' for flag '$flag'. Use --list to see options."
  local next
  next=$(echo "$current" | jq --arg f "$flag" --arg v "$variant" \
         '.flags[$f].defaultVariant = $v')
  write_state "$next"
  ok "Set $flag = $variant"
}

all_off() {
  local current next
  current=$(read_state)
  next=$(echo "$current" | jq '
    .flags = (.flags | with_entries(
      .value.defaultVariant = "off"
    ))
  ')
  write_state "$next"
  ok "All flags set to off"
}

case "${1:-}" in
  --list)    list_flags ;;
  --status)  show_status ;;
  --all-off) all_off ;;
  -h|--help) sed -n '2,12p' "$0" ;;
  "")        err "Usage: $0 --list | --status | --all-off | <flag> <variant>" ;;
  *)
    [[ $# -eq 2 ]] || err "Usage: $0 <flag> <variant>"
    set_flag "$1" "$2"
    ;;
esac

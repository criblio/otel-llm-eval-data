#!/usr/bin/env bash
# Fetch the upstream OpenTelemetry demo's docker-compose.yml into
# deploy/upstream/ so our override can layer on top.
#
# We don't vendor; we fetch on demand. Re-run this to pick up
# upstream changes.

source "$(dirname "$0")/lib.sh"

require_tools curl

UPSTREAM_REF="${UPSTREAM_REF:-main}"
UPSTREAM_BASE="https://raw.githubusercontent.com/open-telemetry/opentelemetry-demo/${UPSTREAM_REF}"

dest="$DEPLOY_DIR/upstream"
mkdir -p "$dest"

log "Fetching upstream OTel demo from ref '$UPSTREAM_REF'"
curl -fsSL -o "$dest/docker-compose.yml" "$UPSTREAM_BASE/docker-compose.yml" \
  || err "Could not download docker-compose.yml from upstream"
ok "Wrote $dest/docker-compose.yml"

# Some upstream services reference a .env in the same dir.
curl -fsSL -o "$dest/.env" "$UPSTREAM_BASE/.env" 2>/dev/null \
  || warn "No upstream .env (may be normal)"

log "Done. Run 'make up' to start the stack."

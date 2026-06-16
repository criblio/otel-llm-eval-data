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
rm -f \
  "$dest/docker-compose.yml" \
  "$dest/compose.full.yaml" \
  "$dest/compose.observability.yaml" \
  "$dest/.env"

fetch_file() {
  local remote_path="$1"
  local local_path="$2"

  curl -fsSL -o "$local_path" "$UPSTREAM_BASE/$remote_path"
}

log "Fetching upstream OTel demo from ref '$UPSTREAM_REF'"

if fetch_file "docker-compose.yml" "$dest/docker-compose.yml" 2>/dev/null; then
  ok "Wrote $dest/docker-compose.yml"
else
  fetch_file "compose.yaml" "$dest/docker-compose.yml" \
    || err "Could not download docker-compose.yml or compose.yaml from upstream"
  ok "Wrote $dest/docker-compose.yml (from upstream compose.yaml)"

  fetch_file "compose.full.yaml" "$dest/compose.full.yaml" \
    || err "Could not download compose.full.yaml from upstream"
  ok "Wrote $dest/compose.full.yaml"

  fetch_file "compose.observability.yaml" "$dest/compose.observability.yaml" \
    || err "Could not download compose.observability.yaml from upstream"
  ok "Wrote $dest/compose.observability.yaml"
fi

# Some upstream services reference a .env in the same dir.
fetch_file ".env" "$dest/.env" 2>/dev/null \
  || warn "No upstream .env (may be normal)"

log "Done. Run 'make up' to start the stack."

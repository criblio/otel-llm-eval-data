#!/usr/bin/env bash
# Fetch the upstream OpenTelemetry demo's docker-compose.yml into
# deploy/upstream/ so our override can layer on top.
#
# We don't vendor; we fetch on demand. Re-run this to pick up
# upstream changes.

source "$(dirname "$0")/lib.sh"

require_tools curl tar

UPSTREAM_REF="${UPSTREAM_REF:-main}"
UPSTREAM_ARCHIVE="https://github.com/open-telemetry/opentelemetry-demo/archive/${UPSTREAM_REF}.tar.gz"

dest="$DEPLOY_DIR/upstream"
mkdir -p "$dest"
tmp_archive="$(mktemp)"
cleanup() { rm -f "$tmp_archive"; }
trap cleanup EXIT

log "Fetching upstream OTel demo from ref '$UPSTREAM_REF'"

curl -fsSL -o "$tmp_archive" "$UPSTREAM_ARCHIVE" \
  || err "Could not download upstream archive for ref '$UPSTREAM_REF'"

tar -xzf "$tmp_archive" --strip-components=1 -C "$dest" \
  || err "Could not extract upstream archive"

if [[ ! -f "$dest/docker-compose.yml" && -f "$dest/compose.yaml" ]]; then
  cp "$dest/compose.yaml" "$dest/docker-compose.yml"
  ok "Wrote $dest/docker-compose.yml (from upstream compose.yaml)"
elif [[ -f "$dest/docker-compose.yml" ]]; then
  ok "Wrote $dest/docker-compose.yml"
else
  err "Upstream archive did not include docker-compose.yml or compose.yaml"
fi

[[ -f "$dest/compose.full.yaml" ]] && ok "Wrote $dest/compose.full.yaml"
[[ -f "$dest/compose.observability.yaml" ]] && ok "Wrote $dest/compose.observability.yaml"
[[ -f "$dest/.env" ]] || warn "No upstream .env (may be normal)"

log "Done. Run 'make up' to start the stack."

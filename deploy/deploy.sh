#!/usr/bin/env bash
# Deploys RNews to the shared server: syncs this checkout's source, then
# builds a release there, migrates and restarts (deploy/build.sh).
#
#   deploy/deploy.sh [ssh-host]     # default: actuallyHostThemAll
#
# Only the main README is copied: one in priv/static would be published on
# every news site, and one in rel/overlays would end up in the release.
#
# The first deploy needs the one-time server setup in README.md, "Deploying".
set -euo pipefail

host="${1:-actuallyHostThemAll}"
cd "$(dirname "$0")/.."

rsync -az --delete \
  --exclude /_build --exclude /deps --exclude /.git --exclude /.claude \
  --exclude /.elixir_ls --exclude node_modules \
  --exclude /priv/static/assets --exclude /priv/static/cache_manifest.json \
  --exclude /tmp --exclude /cover --exclude '/*/**README.md' \
  ./ "$host:/opt/rnews/src/"

ssh "$host" 'chown -R rnews:rnews /opt/rnews/src && bash /opt/rnews/src/deploy/build.sh'

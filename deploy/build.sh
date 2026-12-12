#!/usr/bin/env bash
# Runs on the server as root (deploy.sh calls it). Builds a release from
# /opt/rnews/src as the rnews user, migrates, switches /opt/rnews/current to
# it and restarts the service. A failed build leaves the running release alone.
set -euo pipefail

src=/opt/rnews/src
release=/opt/rnews/releases/$(date -u +%Y%m%d%H%M%S)

# The box is shared: cap the build's memory so it can never push a
# neighbouring app into the OOM killer, and keep it at low CPU priority.
as_rnews() {
  systemd-run --quiet --scope -p MemoryMax=3G -- \
    nice -n 10 runuser -u rnews -- \
    env HOME=/var/lib/rnews MIX_ENV=prod PUPPETEER_CACHE_DIR=/opt/rnews/puppeteer \
    PATH=/usr/local/bin:/usr/bin:/bin LANG=C.UTF-8 \
    bash -c "cd $src && $1"
}

# Units ship with the code, so a deploy also updates them.
install -m 644 "$src"/deploy/systemd/rnews* /etc/systemd/system/
systemctl daemon-reload
systemctl enable --quiet rnews

as_rnews 'mix local.hex --force --if-missing && mix local.rebar --force --if-missing'
as_rnews 'mix deps.get --only prod && mix compile'
as_rnews 'cd priv/crawler && npm ci --no-audit --no-fund && npx puppeteer browsers install'
as_rnews 'mix assets.setup && mix assets.deploy'
install -d -o rnews -g rnews /opt/rnews/releases
as_rnews "mix release --overwrite --path $release"

# Migrations run before the switch, with the production environment.
runuser -u rnews -- bash -c "set -a; . /etc/rnews.env; set +a; $release/bin/migrate"

ln -sfn "$release" /opt/rnews/current
systemctl restart rnews

host=$(sed -n 's/^PHX_HOST=//p' /etc/rnews.env)
port=$(sed -n 's/^PORT=//p' /etc/rnews.env)
for _ in $(seq 1 30); do
  if curl -fsS -o /dev/null -H "Host: $host" -H 'X-Forwarded-Proto: https' \
       "http://127.0.0.1:${port:-4031}/users/log-in"; then
    echo "rnews is up: $release"
    # Keep the three newest releases.
    ls -1d /opt/rnews/releases/* | sort | head -n -3 | xargs -r rm -rf
    exit 0
  fi
  sleep 2
done

echo "rnews did not answer after the restart; see journalctl -u rnews" >&2
exit 1

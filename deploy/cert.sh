#!/usr/bin/env bash
# Serves a custom domain over HTTPS once its DNS points at this server:
# issues a Let's Encrypt certificate, enables deploy/nginx/custom-domain.conf
# for it and reloads nginx. Run by rnews-cert@<domain>.timer, which this
# script disables once the domain is live. Safe to run by hand.
set -euo pipefail

domain="$1"
site="/etc/nginx/sites-available/rnews-$domain"
enabled="/etc/nginx/sites-enabled/rnews-$domain"

if [[ -e "$enabled" && -d "/etc/letsencrypt/live/$domain" ]]; then
  systemctl disable --now "rnews-cert@$domain.timer" 2>/dev/null || true
  exit 0
fi

# Only ask Let's Encrypt once DNS is right: failed validations are rate limited.
addresses=$(getent ahostsv4 "$domain" | awk '{print $1}' | sort -u || true)
ours=$(hostname -I)
match=no
for a in $addresses; do [[ " $ours " == *" $a "* ]] && match=yes; done
if [[ $match == no ]]; then
  echo "$domain does not point here yet (${addresses:-no A record})"
  exit 0
fi

certbot certonly --webroot -w /var/www/html -d "$domain" \
  --non-interactive --agree-tos --keep-until-expiring

sed "s/__DOMAIN__/$domain/g" /opt/rnews/src/deploy/nginx/custom-domain.conf > "$site"
ln -sfn "$site" "$enabled"
if ! nginx -t; then
  rm -f "$enabled"
  echo "nginx rejected the config for $domain; left it disabled" >&2
  exit 1
fi
systemctl reload nginx
echo "$domain is live over HTTPS"
systemctl disable --now "rnews-cert@$domain.timer" 2>/dev/null || true

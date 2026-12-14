#!/usr/bin/env bash
# Shows what is left of the Claude credit, what it has to cover until new
# credit comes, and whether backfill may run (RNews.Budget). With an amount, it
# first notes that this many dollars are left, as after buying credit. The
# Claude Console shows the amount; there is no API for it.
#
#   deploy/credit.sh          # show
#   deploy/credit.sh 60       # $60 is left now
#
# RNEWS_HOST sets another ssh host than actuallyHostThemAll.
set -euo pipefail

amount="${1:-}"
if [[ -n "$amount" && ! "$amount" =~ ^[0-9]+(\.[0-9]+)?$ ]]; then
  echo "usage: deploy/credit.sh [dollars left, such as 60 or 12.50]" >&2
  exit 2
fi

ssh "${RNEWS_HOST:-actuallyHostThemAll}" "cd /var/lib/rnews && runuser -u rnews -- bash -c \
  'set -a; . /etc/rnews.env; set +a; /opt/rnews/current/bin/rnews eval \"RNews.Release.credit($amount)\"'"

#!/bin/bash
# Runs the image as a deployment does and tests a site on it: MariaDB, Redis,
# backend, websocket, worker and nginx (scripts/site-test.compose.yaml).
# Creates a site with the apps of sites/apps.txt in its order, migrates it,
# backs it up and restores it, and runs scripts/site-test-site.py in the
# backend: installed apps, a printed PDF, a background job, the answers
# through nginx (page, API, assets, Socket.IO), and an e-invoice made and
# received.
# With --from <image>, the site is created with that image (the previous main
# tag) and then moved to <image> as a user does: uninstall-app with the old
# image for the apps the new one drops, then the new image's apps.txt,
# `bench migrate`, and install-app for the apps it adds.
# Removes the stack and its volumes at the end; prints the services' logs if
# it failed. Needs docker compose. Run by CI after the smoke test.
# Usage: scripts/site-test.sh <image> [--from <image>]
set -euo pipefail
cd "$(dirname "$0")/.."

image=${1:?usage: $0 <image> [--from <image>]}
from=""
if [[ $# -gt 1 ]]; then
  [[ "$2" == --from && -n "${3:-}" ]] || { echo "usage: $0 <image> [--from <image>]" >&2; exit 2; }
  from=$3
fi
site=test.localhost
MARIADB_IMAGE=$(scripts/tool.sh mariadb)
REDIS_IMAGE=$(scripts/tool.sh redis)
export MARIADB_IMAGE REDIS_IMAGE ZOO_IMAGE=${from:-$image}

compose() { docker compose -p zoo-site-test -f scripts/site-test.compose.yaml "$@"; }
in_backend() { compose run --rm -T backend "$@"; }
apps_of() { docker run --rm --entrypoint cat "$1" sites/apps.txt; }
step() { echo "== $*"; }
# Custom fields an app's uninstall leaves behind although they link to its
# DocTypes: named here and in the guide ("Move to a new tag"), not looked up,
# so one nobody has documented still fails the test.
left_behind() {
  case "$1" in
    eu_einvoice) echo "Purchase Invoice-e_invoice_import" ;;
  esac
}

finish() {
  local rc=$?
  if (( rc != 0 )); then
    echo "Site test failed ($rc); the services' logs:"
    compose logs --no-color --tail=150 || true
  fi
  compose down -v --remove-orphans >/dev/null 2>&1 || true
  exit $rc
}
trap finish EXIT
compose down -v --remove-orphans >/dev/null 2>&1 || true

step "Configure (${ZOO_IMAGE})"
compose up -d --wait db redis
in_backend bash -c '
  bench set-config -g db_host db &&
  bench set-config -gp db_port 3306 &&
  bench set-config -g redis_cache redis://redis:6379 &&
  bench set-config -g redis_queue redis://redis:6379 &&
  bench set-config -g redis_socketio redis://redis:6379 &&
  bench set-config -gp socketio_port 9000 &&
  bench set-config -g chromium_path /usr/lib/chromium/chromium-headless-shell'

step "New site with $(apps_of "$ZOO_IMAGE" | tr '\n' ' ')"
install=()
while read -r app; do
  [[ "$app" == frappe ]] || install+=(--install-app "$app")
done < <(apps_of "$ZOO_IMAGE")
in_backend bench new-site --mariadb-user-host-login-scope=% --db-root-username=root \
  --db-root-password=admin --admin-password=admin "${install[@]}" "$site"

if [[ -n "$from" ]]; then
  # An app the new image drops goes first, with the old image that still has
  # its code (guide, "Move to a new tag"), the last installed first.
  dropped=$(comm -23 <(apps_of "$from" | sort) <(apps_of "$image" | sort))
  for app in $(apps_of "$from" | tac); do
    if grep -qxF "$app" <<<"$dropped"; then
      step "Uninstall $app (dropped in $image)"
      in_backend bench --site "$site" uninstall-app "$app" --yes --no-backup
      while read -r field; do
        [[ -z "$field" ]] || in_backend bench --site "$site" execute frappe.delete_doc \
          --args "[\"Custom Field\", \"$field\"]" </dev/null
      done < <(left_behind "$app")
    fi
  done
  step "Move to $image"
  export ZOO_IMAGE=$image
  apps_of "$image" | in_backend bash -c 'cat > sites/apps.txt'
fi

step "Migrate"
in_backend bench --site "$site" migrate

if [[ -n "$from" ]]; then
  added=$(comm -13 <(apps_of "$from" | sort) <(apps_of "$image" | sort))
  for app in $(apps_of "$image"); do
    if grep -qxF "$app" <<<"$added"; then
      step "Install $app (new in $image)"
      in_backend bench --site "$site" install-app "$app"
    fi
  done
fi

# What a user does before moving to a new tag (guide, "Move to a new tag"):
# the image's MariaDB client against the server, and the files.
step "Back up and restore"
in_backend bash -ec "
  bench --site $site backup --with-files
  dir=sites/$site/private/backups
  db=\$(ls -t \$dir/*-database.sql.gz | head -1)
  public=\$(ls -t \$dir/*-files.tar | grep -v private-files | head -1)
  private=\$(ls -t \$dir/*-private-files.tar | head -1)
  bench --site $site restore \$db --with-public-files \$public --with-private-files \$private \
    --db-root-username root --db-root-password admin
"

step "Start and check"
compose up -d backend websocket worker frontend
compose cp scripts/site-test-site.py backend:/tmp/site-test-site.py
compose exec -T -e ADDED="$(tr '\n' ' ' <<<"${added:-}")" backend \
  /home/frappe/frappe-bench/env/bin/python /tmp/site-test-site.py "$site"
echo "Site test passed: $image${from:+ (from $from)}"

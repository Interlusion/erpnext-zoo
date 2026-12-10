#!/bin/bash
# Checks a built image without a site or database
# (scripts/smoke-test-image.py runs inside it): app set and versions, install
# order, Frappe's dependency pins, group rights, the tools on PATH, PDF/A
# conversion. Run by CI before the push. Usage: scripts/smoke-test.sh <image ref>
set -euo pipefail
cd "$(dirname "$0")/.."

image=${1:?usage: $0 <image ref>}
frappe=$(bash -c 'set -a; . ./build.env; printf %s "$FRAPPE_BRANCH"')

# [["frappe", "v16.52.0"], ["erpnext", "v16.51.1"], ...]: the app's name (the
# repository's, "-" as "_", as bench names it) and pin in install order;
# commit pins as given. The image's sites/apps.txt names the apps.
pins=$(jq -c --arg f "$frappe" \
  '[["frappe", $f]] + [.[] | [(.url | sub("/+$"; "") | sub("\\.git$"; "") | split("/") | last | gsub("-"; "_")), .branch]]' apps.json)

docker run --rm --pull=never -e PINS="$pins" \
  -v "$PWD/scripts/smoke-test-image.py:/tmp/smoke-test-image.py:ro" \
  --entrypoint /home/frappe/frappe-bench/env/bin/python \
  "$image" /tmp/smoke-test-image.py
echo "Smoke test passed: $image"

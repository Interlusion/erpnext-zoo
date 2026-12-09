#!/bin/bash
# Exits 0 when the commits since <base> change a test the image runs (smoke
# and site test, and the site test's database and Redis in tools/Dockerfile),
# 1 when not. CI tests the published image when a pull request changes only
# these. Needs <base> in the clone. Usage: scripts/tests-changed.sh <base ref>
set -euo pipefail
cd "$(dirname "$0")/.."

base=${1:?usage: $0 <base ref>}
range="$base...HEAD"
git rev-parse --verify --quiet "$base" >/dev/null || { echo "no $base in this clone" >&2; exit 2; }
if ! git diff --quiet "$range" -- scripts/smoke-test.sh scripts/smoke-test-image.py \
  scripts/site-test.sh scripts/site-test-site.py scripts/site-test.compose.yaml; then
  exit 0
fi
grep -qE '^[-+]FROM .* AS (mariadb|redis)$' <<<"$(git diff -U0 "$range" -- tools/Dockerfile)"

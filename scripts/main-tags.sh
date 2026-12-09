#!/bin/bash
# Lists the published main tags (<ERPNext version>-<hash>), oldest version
# first, read anonymously from the registry (the package is public). One page
# of up to 1000 tags; fails rather than list a part of them.
# Usage: scripts/main-tags.sh
set -euo pipefail

repo=interlusion/erpnext-zoo
token=$(curl -fsS --retry 3 "https://ghcr.io/token?scope=repository:$repo:pull" | jq -r .token)
headers=$(mktemp)
trap 'rm -f "$headers"' EXIT
tags=$(curl -fsSL --retry 3 -H "Authorization: Bearer $token" -D "$headers" \
  "https://ghcr.io/v2/$repo/tags/list?n=1000" | jq -r '.tags[]')
if grep -qi '^link:' "$headers"; then
  echo "the registry lists more than 1000 tags; page through them in $0" >&2
  exit 1
fi
grep -E '^[0-9]+\.[0-9]+\.[0-9]+-[0-9a-f]{16}$' <<<"$tags" | sort -V || true

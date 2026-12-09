#!/bin/bash
# The image's inputs: apps.json, the settings in build.env, the Containerfile
# (comments and blank lines left out) and resources/. Prints their sha256, or
# with --tag the image tag <ERPNext version>-<first 16 characters of it>.
# Same inputs, same tag: a tag is built once and never overwritten.
# Usage: scripts/bench-hash.sh [--tag]
set -euo pipefail
cd "$(dirname "$0")/.."

hash=$({
  echo apps.json
  cat apps.json
  echo build.env
  grep -E '^[A-Z_]+=' build.env | LC_ALL=C sort
  echo Containerfile
  sed -e '/^[[:space:]]*#/d' -e '/^[[:space:]]*$/d' Containerfile
  find resources -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum
} | sha256sum | cut -d' ' -f1)

if [[ "${1:-}" == --tag ]]; then
  erpnext=$(jq -r '.[0].branch' apps.json)
  echo "${erpnext#v}-${hash:0:16}"
else
  echo "$hash"
fi

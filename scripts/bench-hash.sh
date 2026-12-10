#!/bin/bash
# The image's inputs: apps.json, the settings in build.env, the Containerfile
# and scripts/build.sh (the build's arguments and platform), both without
# comments and blank lines but with the Containerfile's parser directives
# (# syntax=, # check=, # escape=), resources/ and LICENSES/saxonche/ (the
# files the Containerfile copies, .dockerignore). Prints their sha256, or
# with --tag the image tag <ERPNext version>-<first 16 characters of it>.
# Same inputs, same tag: a tag is built once and never overwritten.
# Usage: scripts/bench-hash.sh [--tag]
set -euo pipefail
cd "$(dirname "$0")/.."

code() { # file: its lines without comments and blank lines, directives kept
  sed -E -e '/^#[[:space:]]*(syntax|check|escape)[[:space:]]*=/b' \
    -e '/^[[:space:]]*#/d' -e '/^[[:space:]]*$/d' "$1"
}

hash=$({
  echo apps.json
  cat apps.json
  echo build.env
  grep -E '^[A-Za-z_][A-Za-z0-9_]*=' build.env | LC_ALL=C sort
  echo Containerfile
  code Containerfile
  echo scripts/build.sh
  code scripts/build.sh
  find resources LICENSES/saxonche -type f -print0 | LC_ALL=C sort -z | xargs -0 sha256sum
} | sha256sum | cut -d' ' -f1)

if [[ "${1:-}" == --tag ]]; then
  erpnext=$(jq -r '.[0].branch' apps.json)
  echo "${erpnext#v}-${hash:0:16}"
else
  echo "$hash"
fi

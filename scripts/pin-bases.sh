#!/bin/bash
# Writes the current Docker Hub digests of frappe/base:$BASE_TAG and
# frappe/build:$BUILD_TAG into build.env (BASE_DIGEST, BUILD_DIGEST). Run after
# changing BASE_TAG or BUILD_TAG (`make pin-bases`), then review the diff.
set -euo pipefail
cd "$(dirname "$0")/.."

set -a
# shellcheck disable=SC1091  # build.env is data
. ./build.env
set +a

digest() {
  curl -sf --retry 3 --max-time 30 "https://hub.docker.com/v2/namespaces/frappe/repositories/$1/tags/$2" |
    jq -er '.digest | select(test("^sha256:[0-9a-f]{64}$"))'
}

base=$(digest base "$BASE_TAG") || { echo "no digest for frappe/base:$BASE_TAG" >&2; exit 1; }
build=$(digest build "$BUILD_TAG") || { echo "no digest for frappe/build:$BUILD_TAG" >&2; exit 1; }
sed -i -e "s/^BASE_DIGEST=.*/BASE_DIGEST=$base/" -e "s/^BUILD_DIGEST=.*/BUILD_DIGEST=$build/" build.env
echo "frappe/base:$BASE_TAG@$base"
echo "frappe/build:$BUILD_TAG@$build"

#!/bin/bash
# Builds <image>:<tag> (linux/amd64) into the local engine with the engine's
# own builder, whatever builder is selected; nothing is pushed here. The tag
# is scripts/bench-hash.sh --tag, with the prefix pr- when PREFIX=pr- is set.
# ARCH=arm64 builds for linux/arm64 instead, for tests on such a machine only,
# as <tag>-arm64 (ADR-007); `make build` sets it there.
# In GitHub Actions it writes ref=<image>:<tag> to the step's outputs.
# Usage: scripts/build.sh <image>, e.g. scripts/build.sh ghcr.io/interlusion/erpnext-zoo
set -euo pipefail
cd "$(dirname "$0")/.."

image=${1:?usage: $0 <image>}
arch=${ARCH:-amd64}
case "$arch" in
  amd64) suffix="" ;;
  arm64) suffix=-arm64 ;;
  *) echo "ARCH is '$arch'; this builds amd64 or arm64" >&2; exit 2 ;;
esac
set -a
# shellcheck disable=SC1091  # build.env is data
. ./build.env
set +a
hash=$(scripts/bench-hash.sh)
ref=$image:${PREFIX:-}$(scripts/bench-hash.sh --tag)$suffix

docker buildx build --builder default --platform "linux/$arch" --provenance=false \
  --build-arg FRAPPE_BRANCH --build-arg BASE_TAG --build-arg BASE_DIGEST \
  --build-arg BUILD_TAG --build-arg BUILD_DIGEST \
  --secret id=apps_json,src=apps.json \
  --build-arg CACHE_BUST="$hash" \
  --label org.opencontainers.image.source=https://github.com/Interlusion/erpnext-zoo \
  --label org.opencontainers.image.url=https://github.com/Interlusion/erpnext-zoo \
  --label org.opencontainers.image.title=erpnext-zoo \
  --label org.opencontainers.image.description="ERPNext bench image: Frappe, ERPNext and the apps of apps.json on frappe/base" \
  --label org.opencontainers.image.base.name="docker.io/frappe/base:$BASE_TAG" \
  --label org.opencontainers.image.base.digest="$BASE_DIGEST" \
  --label org.opencontainers.image.revision="$(git rev-parse HEAD)" \
  --label org.opencontainers.image.version="${ref##*:}" \
  --label io.github.interlusion.erpnext-zoo.inputs="$hash" \
  --label io.github.interlusion.erpnext-zoo.apps="$(jq -c '[.[] | {url, branch}]' apps.json)" \
  -f Containerfile -t "$ref" .

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  echo "ref=$ref" >> "$GITHUB_OUTPUT"
fi
echo "Built $ref."

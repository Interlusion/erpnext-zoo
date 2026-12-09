#!/bin/bash
# Prints the pinned image reference of a check or scan tool (a stage name in
# tools/Dockerfile), e.g. scripts/tool.sh trivy. Fails for an unknown name.
set -euo pipefail
cd "$(dirname "$0")/.."

name=${1:?usage: $0 <tool>}
ref=$(sed -n "s/^FROM \([^ ]*@sha256:[0-9a-f]\{64\}\) AS $name\$/\1/p" tools/Dockerfile)
[[ -n "$ref" ]] || { echo "no tool $name pinned by digest in tools/Dockerfile" >&2; exit 1; }
echo "$ref"

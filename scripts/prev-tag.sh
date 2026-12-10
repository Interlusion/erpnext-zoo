#!/bin/bash
# The main tag the upgrade site test moves a site from: the tag of the inputs
# before this change (the first parent's, tagged by its own bench-hash.sh) if
# it is published, else the newest other main tag by version. Prints nothing
# when there is no other main tag; exit 2 when the registry lookup fails.
# In CI the first parent is main before the push, or the base of a pull
# request (its merge commit); the checkout needs two commits.
# Usage: scripts/prev-tag.sh <tag>   (with or without pr-)
set -euo pipefail
cd "$(dirname "$0")/.."

tag=${1:?usage: $0 <tag>}
tag=${tag#pr-}
tags=$(scripts/main-tags.sh) || exit 2
others=$(grep -vxF "$tag" <<<"$tags" || true)
[[ -n "$others" ]] || exit 0

parent=""
if git rev-parse --verify --quiet 'HEAD^1' >/dev/null; then
  tree=$(mktemp -d)
  trap 'rm -rf "$tree"' EXIT
  git archive 'HEAD^1' | tar -x -C "$tree"
  parent=$("$tree/scripts/bench-hash.sh" --tag 2>/dev/null) || parent=""
fi
if [[ -n "$parent" ]] && grep -qxF "$parent" <<<"$others"; then
  echo "$parent"
else
  tail -1 <<<"$others"
fi

#!/bin/bash
# The main tag the upgrade site test moves a site from: the last published one
# before this change. Walks back from the first parent (in CI main before the
# push, or the base of a pull request) along the first parents, takes each
# commit's tag from its own bench-hash.sh, and prints the first that is
# published and isn't <tag>; nothing when there is none. Exit 2 when the
# registry lookup fails or a shallow clone ends before a tag is found.
# Usage: scripts/prev-tag.sh <tag>   (with or without pr-)
set -euo pipefail
cd "$(dirname "$0")/.."

tag=${1:?usage: $0 <tag>}
tag=${tag#pr-}
tags=$(scripts/main-tags.sh) || exit 2
others=$(grep -vxF "$tag" <<<"$tags" || true)
[[ -n "$others" ]] || exit 0

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
commits=$(git rev-list --first-parent --skip=1 HEAD)
for commit in $commits; do
  rm -rf "$work/tree"
  mkdir "$work/tree"
  git archive "$commit" | tar -x -C "$work/tree"
  candidate=$("$work/tree/scripts/bench-hash.sh" --tag 2>/dev/null) || continue
  if grep -qxF "$candidate" <<<"$others"; then
    echo "$candidate"
    exit 0
  fi
done
if [[ "$(git rev-parse --is-shallow-repository)" == true ]]; then
  echo "no published tag in this shallow clone; fetch the full history" >&2
  exit 2
fi

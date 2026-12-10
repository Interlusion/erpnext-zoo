#!/bin/bash
# Static checks of the inputs, no network: every app in apps.json is pinned to
# a release tag or a full commit SHA, erpnext first, and build.env agrees with
# it, and README.md's version table matches. Which apps the image holds is
# decided by its users, not checked here.
# Run by CI and `make check`.
set -euo pipefail
cd "$(dirname "$0")/.."

fail=0
err() { echo "::error::$*"; fail=1; }
semver='^v[0-9]+\.[0-9]+\.[0-9]+$'

jq -e 'type == "array" and length > 0' apps.json >/dev/null || { err "apps.json is not a non-empty JSON array"; exit 1; }

# A branch moves, so the same tag could be built twice with different code.
while IFS=$'\t' read -r url branch; do
  [[ -n "$url" && -n "$branch" ]] || { err "apps.json entry without url or branch"; continue; }
  [[ "$branch" =~ $semver || "$branch" =~ ^[0-9a-f]{40}$ ]] ||
    err "$url is pinned to '$branch', not a vX.Y.Z tag or a full commit SHA"
done < <(jq -r '.[] | [.url // "", .branch // ""] | @tsv' apps.json)

mapfile -t urls < <(jq -r '.[].url | sub("/+$"; "") | sub("\\.git$"; "")' apps.json)
[[ "${urls[0]}" == https://github.com/frappe/erpnext ]] || err "the first apps.json entry must be https://github.com/frappe/erpnext"
# GitHub URLs are case-insensitive.
dups=$(printf '%s\n' "${urls[@]}" | tr '[:upper:]' '[:lower:]' | sort | uniq -d)
[[ -z "$dups" ]] || err "apps.json lists more than once: $dups"

erpnext=$(jq -r '.[0].branch' apps.json)
[[ "$erpnext" =~ $semver ]] || err "erpnext must be pinned to a vX.Y.Z tag (the image tag starts with its version), not '$erpnext'"

set -a
# shellcheck disable=SC1091  # build.env is data, checked below
. ./build.env
set +a
for v in FRAPPE_BRANCH BASE_TAG BASE_DIGEST BUILD_TAG BUILD_DIGEST BENCH_BUILD; do
  [[ -n "${!v:-}" ]] || err "$v missing in build.env"
done
for v in FRAPPE_BRANCH BASE_TAG BUILD_TAG; do
  [[ "${!v:-}" =~ $semver ]] || err "$v='${!v:-}' is not an exact vX.Y.Z tag"
done
for v in BASE_DIGEST BUILD_DIGEST; do
  [[ "${!v:-}" =~ ^sha256:[0-9a-f]{64}$ ]] || err "$v='${!v:-}' is not a sha256 digest"
done
[[ "${BENCH_BUILD:-}" =~ ^[1-9][0-9]*$ ]] || err "BENCH_BUILD='${BENCH_BUILD:-}' is not a positive number"
[[ "${FRAPPE_BRANCH%%.*}" == "${erpnext%%.*}" ]] ||
  err "Frappe $FRAPPE_BRANCH and ERPNext $erpnext are different major versions"
# The apps release one line per Frappe major (v16.x for Frappe 16). An app with
# a version line of its own goes into own_versions, by its name.
own_versions=(haflinger_saddle)
while IFS=$'\t' read -r url branch; do
  name=${url%/}; name=${name%.git}; name=${name##*/}; name=${name//-/_} # the app's name, as bench names it
  [[ "$branch" =~ $semver && " ${own_versions[*]} " != *" $name "* ]] || continue
  [[ "${branch%%.*}" == "${FRAPPE_BRANCH%%.*}" ]] ||
    err "$name $branch is not of Frappe's major version (${FRAPPE_BRANCH%%.*}); if it has a version line of its own, add it to own_versions"
done < <(jq -r '.[1:][] | [.url, .branch] | @tsv' apps.json)

# README's version table and base line: the one sanctioned copy of the pins.
readme_row() { # name version: a row "| [name](url) | `version` |", compared as text
  awk -v name="| [$1](" -v version="\`$2\` |" '
    index($0, name) == 1 && index(substr($0, index($0, ") | ") + 4), version) == 1 { found = 1 }
    END { exit !found }' README.md || err "README.md's table lacks $1 at $2"
}
readme_row frappe "$FRAPPE_BRANCH"
while IFS=$'\t' read -r url branch; do
  name=${url%/}; name=${name%.git}; name=${name##*/}; readme_row "${name//-/_}" "$branch"
done < <(jq -r '.[] | [.url, .branch] | @tsv' apps.json)
rows=$(grep -cE '^\| \[[^]]+\]\([^)]*\) \| `' README.md || true)
(( rows == ${#urls[@]} + 1 )) || err "README.md's table has $rows apps, apps.json and Frappe make $(( ${#urls[@]} + 1 ))"
docker_pin=$(sed -n 's/^# Based on frappe_docker \(v[^ ]*\) .*/\1/p' Containerfile)
grep -qF "Built on \`frappe/base:$BASE_TAG\` and \`frappe/build:$BUILD_TAG\`" README.md ||
  err "README.md doesn't name frappe/base:$BASE_TAG and frappe/build:$BUILD_TAG"
grep -qF "from frappe_docker \`$docker_pin\`'s recipe" README.md || err "README.md doesn't name frappe_docker $docker_pin"

# frappe_docker's tagging so far, not a hard rule: warn only.
[[ "$BASE_TAG" == "$FRAPPE_BRANCH" ]] || echo "::warning::BASE_TAG=$BASE_TAG differs from FRAPPE_BRANCH=$FRAPPE_BRANCH"
[[ "$BUILD_TAG" == "$FRAPPE_BRANCH" ]] || echo "::warning::BUILD_TAG=$BUILD_TAG differs from FRAPPE_BRANCH=$FRAPPE_BRANCH"

[[ $fail -eq 0 ]] && echo "Pins OK: $(scripts/bench-hash.sh --tag), Frappe $FRAPPE_BRANCH, ${#urls[@]} apps."
exit $fail

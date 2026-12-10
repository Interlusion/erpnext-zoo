#!/bin/bash
# Lists newer upstream releases for every pin, within the pinned major version
# (a major upgrade is planned, not picked up). No GitHub API: tags come from
# `git ls-remote`, the age of the ERPNext pin from its tag's commit, image tags
# from Docker Hub.
#
# Policy (docs/guides/maintaining.md, "Updates"):
#   - an app other than ERPNext with a newer release is due: they release
#     rarely. For an app on 0.x (its own version line), "the major" is v0,
#     so a new minor, which may break, is due too: read its notes in the PR;
#   - ERPNext releases almost weekly; it is due only when the pinned release is
#     older than MAX_ERPNEXT_AGE_DAYS (default 30) and a newer one exists;
#   - Frappe, the base images and frappe_docker (the release the Containerfile
#     and resources/ follow, named in the Containerfile header) follow ERPNext
#     and are listed for information;
#   - a base image whose tag now has another digest than the pinned one is
#     due: frappe_docker rebuilt it (Debian or Python fixes, say).
# With --fail: exit 2 if any lookup failed, else 1 if anything is due, else 0.
# With --write: applies what is due to apps.json, build.env and README's
# table: each due app to its latest release; a due ERPNext with the Frappe
# release its official image was built with (build-arg FRAPPE_BRANCH in the
# provenance of frappe/erpnext:<version>), BASE_TAG and BUILD_TAG set to it
# (frappe_docker tags them by the Frappe version), their digests
# (scripts/pin-bases.sh) and BENCH_BUILD back to 1; a re-pushed base image
# with its new digest (scripts/pin-bases.sh). Prints what it changed
# after the table. frappe_docker is never bumped: its Containerfile and
# resources/ are compared by hand (docs/guides/maintaining.md, "Updates").
# The table goes to stdout and, in CI, to the job summary.
# Usage: scripts/check-updates.sh [--fail] [--write]
set -euo pipefail
cd "$(dirname "$0")/.."

fail_mode=0 write_mode=0
for arg in "$@"; do
  case "$arg" in
    --fail) fail_mode=1 ;;
    --write) write_mode=1 ;;
    *) echo "usage: $0 [--fail] [--write]" >&2; exit 2 ;;
  esac
done
max_age=${MAX_ERPNEXT_AGE_DAYS:-30}
export GIT_TERMINAL_PROMPT=0

set -a
# shellcheck disable=SC1091  # build.env is data
. ./build.env
set +a

updates=0 due=0 failed=0
out=()
bumps=() # "url<TAB>latest" of each due app, ERPNext included

hub() { curl -sf --retry 3 --max-time 30 "https://hub.docker.com/v2/namespaces/frappe/repositories/$1"; }

# Highest vMAJOR.x.y tag of a git repo, pre-releases (beta, rc) skipped.
latest_git() {
  timeout 60 git ls-remote --tags --refs "$1" "refs/tags/$2.*" |
    sed 's|.*refs/tags/||' | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -1
}

# Highest vMAJOR.x.y tag of a frappe/* Docker Hub image (all pages; any
# failed page fails the lookup).
latest_hub() {
  local url="$1/tags?page_size=100&name=$2." page names=""
  for _ in 1 2 3 4 5 6 7 8 9 10; do
    page=$(curl -sf --retry 3 --max-time 30 "https://hub.docker.com/v2/namespaces/frappe/repositories/$url") || return 1
    names+=$(jq -r '.results[].name' <<<"$page")$'\n'
    url=$(jq -r '.next // empty' <<<"$page" | sed 's|.*/repositories/||')
    [[ -n "$url" ]] || break
  done
  printf '%s' "$names" | grep -E '^v[0-9]+\.[0-9]+\.[0-9]+$' | sort -V | tail -1
}

# Highest frappe_docker release within the pinned major version. From v4.4.0
# its tags carry the Frappe major (v4.4.0+f16); others are skipped.
latest_frappe_docker() {
  local fmajor=${FRAPPE_BRANCH#v}
  fmajor=${fmajor%%.*}
  timeout 60 git ls-remote --tags --refs https://github.com/frappe/frappe_docker "refs/tags/$1.*" |
    sed 's|.*refs/tags/||' | grep -E "^v[0-9]+\.[0-9]+\.[0-9]+(\+f$fmajor)?\$" | sort -V | tail -1
}

# Unix time of a release: its tag's commit, fetched without history or files.
# Not Docker Hub's push date, which moves when the image is pushed again.
released() { # url tag
  local dir rc=0
  dir=$(mktemp -d)
  { git init -q --bare "$dir" &&
    timeout 60 git -C "$dir" fetch -q --depth 1 --filter=tree:0 "$1" "refs/tags/$2" &&
    git -C "$dir" log -1 --format=%ct FETCH_HEAD; } || rc=$?
  rm -rf "$dir"
  return "$rc"
}

newer() { [[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" == "$2" ]]; }
major() { echo "${1%%.*}"; }

row() { # name pinned latest kind(app|erpnext|info) [age-days] [url]
  local mark=""
  if [[ -z "$3" ]]; then
    mark="lookup failed"; failed=$((failed + 1))
  elif newer "$2" "$3"; then
    updates=$((updates + 1)); mark="update"
    case "$4" in
      app) mark="update (due)"; due=$((due + 1)); bumps+=("$6"$'\t'"$3") ;;
      erpnext)
        if [[ -z "${5:-}" ]]; then mark="update (pin age: lookup failed)"; failed=$((failed + 1))
        elif (( $5 > max_age )); then mark="update (due: pin is $5 days old)"
        else mark="update (pin is $5 days old)"; fi
        [[ "$mark" == *"(due"* ]] && { due=$((due + 1)); bumps+=("$6"$'\t'"$3"); } ;;
    esac
  fi
  out+=("$(printf '| %s | %s | %s | %s |' "$1" "$2" "${3:--}" "$mark")")
}

row frappe "$FRAPPE_BRANCH" "$(latest_git https://github.com/frappe/frappe "$(major "$FRAPPE_BRANCH")" || true)" info
while IFS=$'\t' read -r url branch; do
  name=${url%/}; name=${name%.git}; name=${name##*/}; name=${name//-/_}
  if [[ "$branch" =~ ^[0-9a-f]{40}$ ]]; then
    out+=("| $name | ${branch:0:12} (commit) | - | check by hand |")
    continue
  fi
  latest=$(latest_git "$url" "$(major "$branch")" || true)
  if [[ "$name" == erpnext ]]; then
    age=""
    if [[ -n "$latest" ]] && newer "$branch" "$latest" && date=$(released "$url" "$branch"); then
      age=$(( ($(date -u +%s) - date) / 86400 ))
    fi
    row "$name" "$branch" "$latest" erpnext "$age" "$url"
  else
    row "$name" "$branch" "$latest" app "" "$url"
  fi
done < <(jq -r '.[] | [.url, .branch] | @tsv' apps.json)
row "frappe/base image" "$BASE_TAG" "$(latest_hub base "$(major "$BASE_TAG")" || true)" info
row "frappe/build image" "$BUILD_TAG" "$(latest_hub build "$(major "$BUILD_TAG")" || true)" info
# The pinned base images' digests against their tags' current ones.
repin=0
for image in base build; do
  tag_var=${image^^}_TAG digest_var=${image^^}_DIGEST
  live=$(hub "$image/tags/${!tag_var}" | jq -er '.digest | select(test("^sha256:[0-9a-f]{64}$"))' || true)
  pinned=${!digest_var}
  if [[ -z "$live" ]]; then
    out+=("| frappe/$image:${!tag_var} digest | ${pinned:7:12} | - | lookup failed |"); failed=$((failed + 1))
  elif [[ "$live" != "$pinned" ]]; then
    out+=("| frappe/$image:${!tag_var} digest | ${pinned:7:12} | ${live:7:12} | update (due: re-pushed) |")
    updates=$((updates + 1)); due=$((due + 1)); repin=1
  else
    out+=("| frappe/$image:${!tag_var} digest | ${pinned:7:12} | ${live:7:12} |  |")
  fi
done
docker_pin=$(sed -n 's/^# Based on frappe_docker \(v[^ ]*\) .*/\1/p' Containerfile)
row frappe_docker "${docker_pin:-unknown}" "$([[ -n "$docker_pin" ]] && latest_frappe_docker "$(major "$docker_pin")" || true)" info

{
  echo "| Pin | Current | Latest | |"
  echo "|:--|:--|:--|:--|"
  printf '%s\n' "${out[@]}"
  echo
  echo "$updates update(s), $due due, $failed lookup failure(s). ERPNext is due when the pinned release is older than $max_age days."
  echo "Frappe, the base images and frappe_docker follow ERPNext: see docs/guides/maintaining.md, \"Updates\"."
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"

# The Frappe release frappe/erpnext:<tag> was built with: build-arg
# FRAPPE_BRANCH in the SLSA provenance of its amd64 image.
frappe_of_erpnext() {
  local reg=https://registry-1.docker.io/v2/frappe/erpnext token index digest att prov
  local accept='application/vnd.oci.image.index.v1+json,application/vnd.oci.image.manifest.v1+json'
  token=$(curl -fsS --retry 3 --max-time 30 \
    "https://auth.docker.io/token?service=registry.docker.io&scope=repository:frappe/erpnext:pull" | jq -er .token) || return 1
  get() { curl -fsSL --retry 3 --max-time 60 -H "Authorization: Bearer $token" -H "Accept: $accept" "$reg/$1"; }
  index=$(get "manifests/$1") || return 1
  digest=$(jq -er '[.manifests[] | select(.platform.os == "linux" and .platform.architecture == "amd64")][0].digest' <<<"$index") || return 1
  att=$(jq -er --arg d "$digest" '[.manifests[] | select(.annotations["vnd.docker.reference.digest"] == $d)][0].digest' <<<"$index") || return 1
  prov=$(get "manifests/$att" | jq -er '[.layers[] | select(.annotations["in-toto.io/predicate-type"] | test("slsa.dev/provenance"))][0].digest') || return 1
  get "blobs/$prov" | jq -er '.predicate.buildDefinition.externalParameters.request.args["build-arg:FRAPPE_BRANCH"]
    // .predicate.invocation.parameters.args["build-arg:FRAPPE_BRANCH"] | select(test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))'
}

# README's version cell of an app: | [name](url) | `pin` |
readme_pin() { # name old new
  awk -v name="| [$1](" -v old="| \`$2\` |" -v new="| \`$3\` |" '
    index($0, name) == 1 && (i = index($0, old)) { $0 = substr($0, 1, i - 1) new substr($0, i + length(old)) }
    { print }' README.md > README.md.new && mv README.md.new README.md
}

if [[ $write_mode -eq 1 && (${#bumps[@]} -gt 0 || $repin -eq 1) ]]; then
  echo
  echo "Bumped:"
  for bump in "${bumps[@]}"; do
    IFS=$'\t' read -r url latest <<<"$bump"
    name=${url%/}; name=${name%.git}; name=${name##*/}; name=${name//-/_}
    old=$(jq -r --arg u "$url" '.[] | select(.url == $u) | .branch' apps.json)
    if [[ "$name" == erpnext ]]; then
      if ! frappe=$(frappe_of_erpnext "$latest"); then
        echo "- $name stays at $old: no Frappe release found in the provenance of frappe/erpnext:$latest"
        continue
      fi
      sed -i -e "s/^FRAPPE_BRANCH=.*/FRAPPE_BRANCH=$frappe/" -e "s/^BASE_TAG=.*/BASE_TAG=$frappe/" \
        -e "s/^BUILD_TAG=.*/BUILD_TAG=$frappe/" -e "s/^BENCH_BUILD=.*/BENCH_BUILD=1/" build.env
      readme_pin frappe "$FRAPPE_BRANCH" "$frappe"
      sed -i "s|Built on \`frappe/base:$BASE_TAG\` and \`frappe/build:$BUILD_TAG\`|Built on \`frappe/base:$frappe\` and \`frappe/build:$frappe\`|" README.md
      if ! scripts/pin-bases.sh >/dev/null; then
        echo "- the digests of frappe/base and frappe/build $frappe: lookup failed" >&2
        exit 2
      fi
      echo "- frappe $FRAPPE_BRANCH → $frappe, with frappe/base and frappe/build (frappe/erpnext:$latest was built with it)"
    fi
    jq --arg u "$url" --arg b "$latest" 'map(if .url == $u then .branch = $b else . end)' apps.json > apps.json.new
    mv apps.json.new apps.json
    readme_pin "$name" "$old" "$latest"
    echo "- $name $old → $latest"
  done
  # Re-pushed base images; an ERPNext bump above has pinned new ones already.
  if [[ $repin -eq 1 ]] && grep -qx "BASE_TAG=$BASE_TAG" build.env; then
    if ! scripts/pin-bases.sh >/dev/null; then
      echo "- the digests of frappe/base and frappe/build $BASE_TAG: lookup failed" >&2
      exit 2
    fi
    echo "- frappe/base and frappe/build $BASE_TAG: new digests (re-pushed)"
  fi
fi

if [[ $fail_mode -eq 1 ]]; then
  (( failed > 0 )) && exit 2
  (( due > 0 )) && exit 1
fi
exit 0

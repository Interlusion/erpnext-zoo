#!/bin/bash
# Lists newer upstream releases for every pin, within the pinned major version
# (a major upgrade is planned, not picked up). No GitHub API: tags come from
# `git ls-remote`, image tags and dates from Docker Hub.
#
# Policy (README, "Updates"):
#   - an ALYF app with a newer release is due: they release rarely;
#   - ERPNext releases almost weekly; it is due only when the pinned release is
#     older than MAX_ERPNEXT_AGE_DAYS (default 30) and a newer one exists;
#   - Frappe, the base images and frappe_docker (the release the Containerfile
#     and resources/ follow, named in the Containerfile header) follow ERPNext
#     and are listed for information.
# With --fail: exit 2 if any lookup failed, else 1 if anything is due, else 0.
# The table goes to stdout and, in CI, to the job summary.
set -euo pipefail
cd "$(dirname "$0")/.."

fail_mode=0
[[ "${1:-}" == "--fail" ]] && fail_mode=1
max_age=${MAX_ERPNEXT_AGE_DAYS:-30}
export GIT_TERMINAL_PROMPT=0

set -a
# shellcheck disable=SC1091  # build.env is data
. ./build.env
set +a

updates=0 due=0 failed=0
out=()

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

newer() { [[ "$1" != "$2" && "$(printf '%s\n%s\n' "$1" "$2" | sort -V | tail -1)" == "$2" ]]; }
major() { echo "${1%%.*}"; }

row() { # name pinned latest kind(app|erpnext|info) [age-days]
  local mark=""
  if [[ -z "$3" ]]; then
    mark="lookup failed"; failed=$((failed + 1))
  elif newer "$2" "$3"; then
    updates=$((updates + 1)); mark="update"
    case "$4" in
      app) mark="update (due)"; due=$((due + 1)) ;;
      erpnext)
        # No frappe/erpnext image for the pin on Docker Hub: can't date it, so
        # treat it as due rather than as a lookup failure (which would stop
        # the weekly issue from being updated).
        if [[ -z "${5:-}" ]]; then mark="update (due: pin age unknown)"; due=$((due + 1))
        elif (( $5 > max_age )); then mark="update (due: pin is $5 days old)"; due=$((due + 1))
        else mark="update (pin is $5 days old)"; fi ;;
    esac
  fi
  out+=("$(printf '| %s | %s | %s | %s |' "$1" "$2" "${3:--}" "$mark")")
}

row frappe "$FRAPPE_BRANCH" "$(latest_git https://github.com/frappe/frappe "$(major "$FRAPPE_BRANCH")" || true)" info
while IFS=$'\t' read -r url branch; do
  name=${url%/}; name=${name%.git}; name=${name##*/}
  if [[ "$branch" =~ ^[0-9a-f]{40}$ ]]; then
    out+=("| $name | ${branch:0:12} (commit) | - | check by hand |")
    continue
  fi
  latest=$(latest_git "$url" "$(major "$branch")" || true)
  if [[ "$name" == erpnext ]]; then
    pushed=$(hub "erpnext/tags/$branch" | jq -r '.tag_last_pushed // empty' || true)
    age=""
    [[ -n "$pushed" ]] && age=$(( ($(date -u +%s) - $(date -u -d "$pushed" +%s)) / 86400 ))
    row "$name" "$branch" "$latest" erpnext "$age"
  else
    row "$name" "$branch" "$latest" app
  fi
done < <(jq -r '.[] | [.url, .branch] | @tsv' apps.json)
row "frappe/base image" "$BASE_TAG" "$(latest_hub base "$(major "$BASE_TAG")" || true)" info
row "frappe/build image" "$BUILD_TAG" "$(latest_hub build "$(major "$BUILD_TAG")" || true)" info
docker_pin=$(sed -n 's/^# Based on frappe_docker \(v[^ ]*\) .*/\1/p' Containerfile)
row frappe_docker "${docker_pin:-unknown}" "$([[ -n "$docker_pin" ]] && latest_frappe_docker "$(major "$docker_pin")" || true)" info

{
  echo "| Pin | Current | Latest | |"
  echo "|:--|:--|:--|:--|"
  printf '%s\n' "${out[@]}"
  echo
  echo "$updates update(s), $due due, $failed lookup failure(s). ERPNext is due when its pin is older than $max_age days."
  echo "Frappe, the base images and frappe_docker follow ERPNext: see README, \"Updates\"."
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"

if [[ $fail_mode -eq 1 ]]; then
  (( failed > 0 )) && exit 2
  (( due > 0 )) && exit 1
fi
exit 0

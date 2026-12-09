#!/bin/bash
# Creates the GitHub release of a published main tag unless it has one: a git
# tag of the same name on the commit the image was built from (its label
# org.opencontainers.image.revision) and notes with the image reference and
# digest, the attestation check, the versions that changed since the previous
# release, and the merged pull requests (GitHub's generated notes). A tag
# that has a release is left alone, so a rerun changes nothing and a merge
# without a new image creates the release a published tag still lacks.
# Only the tag of the current inputs (scripts/bench-hash.sh --tag) is marked
# "Latest", so a release created late for an older tag doesn't take it.
# --all does this for every main tag in the registry, oldest version first,
# and fails if one failed. Needs the git history with tags (fetch-depth 0)
# and, unless --dry-run, gh with contents write (GH_TOKEN). Reads the registry
# anonymously (the package is public). Run by build.yml on main with --all.
# Usage: scripts/release.sh <tag>|--all [--dry-run]   (--dry-run prints the notes)
set -euo pipefail
cd "$(dirname "$0")/.."

tag=${1:?usage: $0 <tag>|--all [--dry-run]}
dry_run=false
[[ "${2:-}" == --dry-run ]] && dry_run=true
image=ghcr.io/interlusion/erpnext-zoo
repo=${image#ghcr.io/}
tag_re='^[0-9]+\.[0-9]+\.[0-9]+-[0-9a-f]{16}$'

token=$(curl -fsS --retry 3 "https://ghcr.io/token?scope=repository:$repo:pull" | jq -r .token)
registry() { curl -fsSL --retry 3 -H "Authorization: Bearer $token" "$@"; }

if [[ "$tag" == --all ]]; then
  # One page of up to 1000 tags; a Link header means there are more, which
  # would hide tags: fail rather than skip them.
  headers=$(mktemp)
  trap 'rm -f "$headers"' EXIT
  tags=$(registry -D "$headers" "https://ghcr.io/v2/$repo/tags/list?n=1000" | jq -r '.tags[]')
  if grep -qi '^link:' "$headers"; then
    echo "the registry lists more than 1000 tags; page through them here" >&2
    exit 1
  fi
  fail=0
  while read -r t; do
    scripts/release.sh "$t" "${@:2}" </dev/null || fail=1
  done < <(grep -E "$tag_re" <<<"$tags" | sort -V)
  exit $fail
fi
[[ "$tag" =~ $tag_re ]] || { echo "not a main tag: $tag" >&2; exit 2; }

if ! $dry_run; then
  if out=$(gh release view "$tag" --json tagName 2>&1); then
    echo "Release $tag exists; nothing to do."
    exit 0
  fi
  grep -q 'release not found' <<<"$out" || { echo "gh release view $tag: $out" >&2; exit 1; }
fi

# The image: digest and the commit it was built from.
accept='application/vnd.oci.image.manifest.v1+json,application/vnd.docker.distribution.manifest.v2+json'
digest=$(registry -I -H "Accept: $accept" "https://ghcr.io/v2/$repo/manifests/$tag" |
  tr -d '\r' | sed -n 's/^docker-content-digest: *//Ip')
config=$(registry -H "Accept: $accept" "https://ghcr.io/v2/$repo/manifests/$digest" | jq -r .config.digest)
rev=$(registry "https://ghcr.io/v2/$repo/blobs/$config" |
  jq -r '.config.Labels["org.opencontainers.image.revision"] // empty')
[[ "$digest" == sha256:* && -n "$rev" ]] || { echo "no digest or revision label for $image:$tag" >&2; exit 1; }
if ! git cat-file -e "$rev^{commit}" 2>/dev/null || ! git merge-base --is-ancestor "$rev" HEAD; then
  echo "$image:$tag was built from $rev, which isn't in this branch's history" >&2
  exit 1
fi

# The previous release: the newest main tag on the history of $rev.
prev=$(git for-each-ref --merged "$rev" --sort=-committerdate --format='%(refname:short)' refs/tags |
  grep -E "$tag_re" | grep -vxF "$tag" | head -1 || true)

# "name<TAB>version" for each pin at a commit.
versions() {
  local env
  env=$(git show "$1:build.env")
  val() { sed -n "s/^$1=//p" <<<"$env"; }
  printf 'frappe\t%s\n' "$(val FRAPPE_BRANCH)"
  git show "$1:apps.json" | jq -r '.[] | [(.url | rtrimstr("/") | rtrimstr(".git") | split("/") | last), .branch] | @tsv'
  printf 'frappe/base\t%s\n' "$(val BASE_TAG)"
  printf 'frappe/build\t%s\n' "$(val BUILD_TAG)"
  printf 'frappe_docker\t%s\n' "$(git show "$1:Containerfile" | sed -n 's/^# Based on frappe_docker \(v[^ ]*\) .*/\1/p')"
  printf 'BENCH_BUILD\t%s\n' "$(val BENCH_BUILD)"
}

notes=$(mktemp)
trap 'rm -f "$notes"' EXIT
{
  echo "\`$image:$tag@$digest\`, built from $rev."
  echo
  echo "Verify: \`gh attestation verify oci://$image:$tag --repo Interlusion/erpnext-zoo --source-ref refs/heads/main\`"
  echo
  if [[ -z "$prev" ]]; then
    echo "### Versions"
    echo
    echo "| | Version |"
    echo "|:--|:--|"
    versions "$rev" | awk -F'\t' '{ printf "| %s | `%s` |\n", $1, $2 }'
  else
    echo "### Versions since $prev"
    echo
    changed=$(join -t $'\t' -a 1 -a 2 -e '' -o 0,1.2,2.2 \
      <(versions "$prev" | sort) <(versions "$rev" | sort) | awk -F'\t' '$2 != $3')
    if [[ -z "$changed" ]]; then
      echo "No version changed; the build itself did (pull requests below)."
    else
      echo "| | Before | Now |"
      echo "|:--|:--|:--|"
      awk -F'\t' '{ printf "| %s | %s | %s |\n", $1, ($2 == "" ? "–" : "`" $2 "`"), ($3 == "" ? "removed" : "`" $3 "`") }' <<<"$changed"
    fi
  fi
} > "$notes"

if $dry_run; then
  cat "$notes"
  exit 0
fi
latest=false
[[ "$tag" == "$(scripts/bench-hash.sh --tag)" ]] && latest=true
args=(--target "$rev" --title "$tag" --notes-file "$notes" --generate-notes "--latest=$latest")
[[ -n "$prev" ]] && args+=(--notes-start-tag "$prev")
gh release create "$tag" "${args[@]}"

#!/bin/bash
# Deletes pull-request images (pr-<tag>) whose package version is older than
# MAX_AGE_DAYS, with their attestations: the version tagged sha256-<digest>
# (the registry's referrers index) and the manifests that index lists.
# Never deletes a version with any other tag (a main tag: images built on it
# pin it), nor a manifest a kept version refers to. Any failed lookup stops
# the run before the first deletion.
# Uses the packages API with gh (GH_TOKEN with packages write, or `gh auth`
# with delete:packages) and reads manifests anonymously from ghcr.io (the
# package is public). Run monthly by cleanup.yml.
# Usage: scripts/delete-pr-images.sh [--dry-run]
# Env: OWNER (organization, Interlusion), PACKAGE (erpnext-zoo),
#      MAX_AGE_DAYS (30).
set -euo pipefail

OWNER=${OWNER:-Interlusion}
PACKAGE=${PACKAGE:-erpnext-zoo}
MAX_AGE_DAYS=${MAX_AGE_DAYS:-30}
dry_run=false
case "${1:-}" in
  --dry-run) dry_run=true ;;
  "") ;;
  *) echo "usage: $0 [--dry-run]" >&2; exit 2 ;;
esac

api=/orgs/$OWNER/packages/container/$PACKAGE/versions
repo=$(tr '[:upper:]' '[:lower:]' <<<"$OWNER/$PACKAGE")

# All versions: {id, digest, tags, updated}.
versions=$(gh api --paginate "$api?per_page=100" |
  jq -s '[add[] | {id, digest: .name, tags: .metadata.container.tags, updated: .updated_at}]')
echo "$(jq length <<<"$versions") versions in $OWNER/$PACKAGE."

token=$(curl -fsS --retry 3 "https://ghcr.io/token?scope=repository:$repo:pull" | jq -r .token)
accept='application/vnd.oci.image.index.v1+json,application/vnd.oci.image.manifest.v1+json'
accept+=',application/vnd.docker.distribution.manifest.list.v2+json,application/vnd.docker.distribution.manifest.v2+json'
# The digests an index lists (none for an image manifest).
children() {
  curl -fsS --retry 3 -H "Authorization: Bearer $token" -H "Accept: $accept" \
    "https://ghcr.io/v2/$repo/manifests/$1" | jq -r '.manifests[]?.digest'
}

# Old pull-request images: every tag starts with pr-.
old=$(jq -r --argjson days "$MAX_AGE_DAYS" '.[]
  | select((.tags | length) > 0 and all(.tags[]; startswith("pr-")))
  | select((.updated | fromdateiso8601) < (now - $days * 86400)) | .digest' <<<"$versions")
jq -r '.[] | select(any(.tags[]; startswith("pr-")) and any(.tags[]; startswith("pr-") | not))
  | "::warning::Skipping \(.digest): pr- tag next to other tags \(.tags | join(", "))"' <<<"$versions"

# Top-level versions to delete: the images and their referrers indexes.
top=$old
for digest in $old; do
  top+=$'\n'$(jq -r --arg t "sha256-${digest#sha256:}" '.[]
    | select((.tags | length) > 0 and all(.tags[]; . == $t or startswith($t + "."))) | .digest' <<<"$versions")
done
top=$(grep -v '^$' <<<"$top" | sort -u || true)
if [[ -z "$top" ]]; then
  echo "No pr- image older than $MAX_AGE_DAYS days."
  exit 0
fi

# Manifests the deleted versions list, and those every kept tagged version
# lists: a manifest both refer to stays.
listed=""
for digest in $top; do listed+=$(children "$digest")$'\n'; done
protected=""
for digest in $(jq -r '.[] | select((.tags | length) > 0) | .digest' <<<"$versions" | grep -vxF "$top"); do
  protected+=$digest$'\n'$(children "$digest")$'\n'
done
untagged=$(jq -r '.[] | select((.tags | length) == 0) | .digest' <<<"$versions")
listed=$(grep -v '^$' <<<"$listed" | sort -u | grep -xF "$untagged" | grep -vxF "${protected:-none}" || true)

# Images and indexes first, then what they listed.
deleted=0
for digest in $top $listed; do
  read -r id tags < <(jq -r --arg d "$digest" '.[] | select(.digest == $d)
    | "\(.id) \(.tags | join(",") | if . == "" then "untagged" else . end)"' <<<"$versions")
  if $dry_run; then
    echo "Would delete $digest ($tags)"
  else
    gh api -X DELETE "$api/$id" >/dev/null
    echo "Deleted $digest ($tags)"
  fi
  deleted=$((deleted + 1))
done
echo "$($dry_run && echo "To delete (dry run)" || echo Deleted): $deleted versions."

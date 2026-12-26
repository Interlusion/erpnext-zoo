#!/bin/bash
# shellcheck disable=SC2016,SC2015  # sed expressions and Markdown in single
# quotes; `ok` always succeeds, so `test && ok || bad` is an if-else.
# Tests of the scripts that decide what is built, published, released and
# deleted, and of the workflow steps that decide it themselves, without network
# or registry: each case runs a script or a step's commands in a scratch
# copy of the checkout (working tree, as a git repository) with stubs for
# docker, gh, curl, sleep and `git ls-remote` on the PATH. Prints one line
# per check; exits 1 if any failed. Run by CI's check job and `make check`.
# Usage: tests/scripts.sh
set -uo pipefail
# The scripts write to these in CI; a stubbed run must not (made-up update
# tables in Build's job summary).
unset GITHUB_STEP_SUMMARY GITHUB_OUTPUT
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
real_git=$(command -v git)
failed=0

ok() { echo "ok    $*"; }
bad() { echo "FAIL  $*"; failed=$((failed + 1)); }
# expect <exit code|fail> <description> <command...>: runs it, output in
# $out; "fail" is any exit code but 0.
expect() {
  local want=$1 what=$2 rc=0
  shift 2
  out=$("$@" 2>&1) || rc=$?
  if [[ $rc -eq ${want/fail/-1} || ($want == fail && $rc -ne 0) ]]; then ok "$what"; else bad "$what (exit $rc, wanted $want)"; printf '%s\n' "$out" | sed 's/^/      /' | tail -15; fi
}
has() { # <description> <text>: $out contains the text
  if grep -qF -- "$2" <<<"$out"; then ok "$1"; else bad "$1 (no \"$2\")"; fi
}
lacks() {
  if grep -qF -- "$2" <<<"$out"; then bad "$1 (\"$2\")"; else ok "$1"; fi
}

# A scratch copy of the checkout with one commit; the current directory.
fresh() {
  rm -rf "$work/repo"
  mkdir -p "$work/repo"
  (cd "$root" && git ls-files -z --cached --others --exclude-standard) |
    (cd "$root" && tar --null -T - -cf -) | tar -xf - -C "$work/repo"
  cd "$work/repo" || exit 1
  git init -q -b main . && commit base
}
# Each commit a second after the last: release.sh picks the previous tag by
# commit date, and commits within one second tie, which git would break by
# the tags' names (hashes of the inputs), so a pin bump could change a case.
commit_time=1700000000
commit() {
  commit_time=$((commit_time + 1))
  git add -A && GIT_COMMITTER_DATE="@$commit_time +0000" GIT_AUTHOR_DATE="@$commit_time +0000" \
    git -c user.name=t -c user.email=t@t commit -qm "$1"
}
# The commands of a workflow's step, its `run: |` block: <workflow> <step name>
step_of() {
  awk -v name="- name: $2" '
    { line = $0; sub(/^ +/, "", line); indent = length($0) - length(line) }
    line == name { found = 1; next }
    found && !body && line == "run: |" { body = indent; next }
    body && line != "" && indent <= body { exit }
    body { print substr($0, body + 3) }' "$root/.github/workflows/$1"
}
edit() { # <file> <sed expression>
  sed -i -e "$2" "$1"
}

# The cases edit an app's pin; they take one from apps.json, so a bump of the
# pins never breaks them: the first app after ERPNext on a vX.Y.Z tag.
read -r app app_url pin < <(jq -r '[.[1:][] | select(.branch | test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))][0]
  | [(.url | sub("/+$"; "") | sub("\\.git$"; "") | split("/") | last | gsub("-"; "_")), .url, .branch] | @tsv' "$root/apps.json")
[[ -n "$pin" ]] || { echo "FAIL  apps.json has no app after ERPNext on a vX.Y.Z tag"; exit 1; }
pin_re=${pin//./\\.}                                     # for sed
pin_next=$(awk -F. -v OFS=. '{ $3 = $3 + 1; print }' <<<"$pin") # v16.3.0 -> v16.3.1
pin_major=${pin%%.*}                                       # v16

# --- stubs --------------------------------------------------------------
mkdir -p "$work/bin"
export PATH="$work/bin:$PATH" STUB="$work/stub"
mkdir -p "$STUB"
cat > "$work/bin/sleep" <<'EOF'
#!/bin/sh
EOF
# docker: $STUB/docker holds "exists", "missing" (docker manifest inspect), an
# error, or "refs": then those listed in $STUB/refs exist. Every call is logged
# to $STUB/docker-calls.
cat > "$work/bin/docker" <<'EOF'
#!/bin/bash
echo "$*" >> "$STUB/docker-calls"
case "$(cat "$STUB/docker" 2>/dev/null)" in
  exists) exit 0 ;;
  missing | refs)
    [[ "$1" == manifest ]] || { [[ "$1" != inspect ]] || echo "x@sha256:pushed"; exit 0; }
    grep -qxF -- "${*: -1}" "$STUB/refs" 2>/dev/null && [[ "$(cat "$STUB/docker")" == refs ]] && exit 0
    echo "manifest unknown" >&2; exit 1 ;;
  *) echo "unauthorized: authentication required" >&2; exit 1 ;;
esac
EOF
# curl for ghcr.io and Docker Hub, from files in $STUB.
cat > "$work/bin/curl" <<'EOF'
#!/bin/bash
url=${*: -1} head=false dump=""
for ((i = 1; i <= $#; i++)); do
  case "${!i}" in
    -I) head=true ;;
    -D) j=$((i + 1)); dump=${!j} ;;
  esac
done
[[ -f "$STUB/curl-fail" ]] && exit 22
[[ -n "$dump" ]] && : > "$dump"
case "$url" in
  *ghcr.io/token* | *auth.docker.io/token*) echo '{"token":"t"}' ;;
  *registry-1.docker.io/v2/frappe/erpnext/manifests/v*)
    jq -nc '{manifests: [{digest: "sha256:amd", platform: {os: "linux", architecture: "amd64"}},
      {digest: "sha256:att", platform: {os: "unknown", architecture: "unknown"},
       annotations: {"vnd.docker.reference.digest": "sha256:amd", "vnd.docker.reference.type": "attestation-manifest"}}]}' ;;
  *registry-1.docker.io/v2/frappe/erpnext/manifests/sha256:att)
    jq -nc '{layers: [{digest: "sha256:prov", annotations: {"in-toto.io/predicate-type": "https://slsa.dev/provenance/v1"}}]}' ;;
  *registry-1.docker.io/v2/frappe/erpnext/blobs/sha256:prov)
    [[ -f "$STUB/frappe-of-erpnext" ]] || exit 22
    jq -nc --arg f "$(cat "$STUB/frappe-of-erpnext")" '{predicate: {buildDefinition: {externalParameters: {request: {args: {"build-arg:FRAPPE_BRANCH": $f}}}}}}' ;;
  */tags/list*) jq -nc --rawfile t "$STUB/tags" '{tags: ($t | split("\n") | map(select(. != "")))}' ;;
  */manifests/sha256:*)
    d=${url##*/manifests/}
    if [[ -f "$STUB/index-$d" ]]; then cat "$STUB/index-$d"; else echo "{\"config\":{\"digest\":\"sha256:cfg${d#sha256:}\"}}"; fi ;;
  */manifests/*) $head && printf 'docker-content-digest: sha256:%s\r\n' "${url##*/manifests/}" ;;
  */blobs/sha256:cfg*)
    t=${url##*/blobs/sha256:cfg}
    jq -nc --arg r "$(cat "$STUB/rev-$t")" '{config: {Labels: {"org.opencontainers.image.revision": $r}}}' ;;
  *hub.docker.com*/repositories/base/tags/v* | *hub.docker.com*/repositories/build/tags/v*)
    # $STUB/hub-<image>-<tag> holds a digest; else one made from the URL.
    image=${url%/tags/*}; image=${image##*/}
    if [[ -f "$STUB/hub-$image-${url##*/}" ]]; then printf '{"digest": "%s"}\n' "$(cat "$STUB/hub-$image-${url##*/}")"
    else printf '{"digest": "sha256:%s"}\n' "$(printf '%s' "$url" | sha256sum | cut -d' ' -f1)"; fi ;;
  *hub.docker.com*/tags\?*) jq -nc --arg v "$(cat "$STUB/hub-latest" 2>/dev/null || echo v16.65.0)" '{results: [{name: $v}], next: null}' ;;
  *) echo "curl stub: no answer for $url" >&2; exit 22 ;;
esac
EOF
# gh api for the packages API; deletions are logged to $STUB/deleted. For the
# releases: $STUB/released exists if the tag has one, $STUB/unattested holds
# the predicate type that doesn't verify, calls that create go to $STUB/created.
# For the update check: every issue, pr and workflow call is logged to
# $STUB/gh-calls; $STUB/issue and $STUB/pr hold the open one's number, and no
# pull request can be opened while $STUB/no-pr exists.
cat > "$work/bin/gh" <<'EOF'
#!/bin/bash
[[ -f "$STUB/gh-fail" ]] && { echo "gh: HTTP 502" >&2; exit 1; }
case "$1 $2" in
  "release view") [[ -f "$STUB/released" ]] && exit 0; echo "release not found" >&2; exit 1 ;;
  "release create") printf '%s\n' "$*" > "$STUB/created"; exit 0 ;;
  "issue list") cat "$STUB/issue" 2>/dev/null; exit 0 ;;
  "pr list") cat "$STUB/pr" 2>/dev/null; exit 0 ;;
  "issue "* | "pr "* | "workflow run")
    echo "$*" >> "$STUB/gh-calls"
    [[ "$1 $2" == "issue edit" ]] && cp "${*: -1}" "$STUB/issue-body"
    [[ "$1 $2" == "pr create" && -f "$STUB/no-pr" ]] && exit 1
    exit 0 ;;
  "attestation verify") [[ ! -f "$STUB/unattested" || "$*" != *"$(cat "$STUB/unattested")"* ]]; exit ;;
esac
if [[ "$*" == *"-X DELETE"* ]]; then echo "${*: -1}" >> "$STUB/deleted"; exit 0; fi
cat "$STUB/versions"
EOF
# git ls-remote answers from $STUB/remote-<repo name>; a fetch from GitHub and
# the date of what it fetched from $STUB/released-at (none: the fetch fails);
# a push is logged to $STUB/git-pushes; the rest is git.
cat > "$work/bin/git" <<EOF
#!/bin/bash
if [[ "\$1" == ls-remote ]]; then
  [[ -f "\$STUB/remote-fail" ]] && exit 128
  url=\${*: -2:1}; name=\${url%/}; name=\${name%.git}; name=\${name##*/}
  while read -r tag; do # the last argument is the pattern
    [[ "refs/tags/\$tag" == \${*: -1} ]] && printf '%040d\trefs/tags/%s\n' 0 "\$tag"
  done 2>/dev/null < "\$STUB/remote-\$name"
  exit 0
fi
case "\$*" in
  *" fetch "*https://*) [[ -f "\$STUB/released-at" ]]; exit ;;
  *" push "*) echo "\$*" >> "\$STUB/git-pushes"; exit ;;
  *" log "*FETCH_HEAD) cat "\$STUB/released-at"; exit ;;
esac
exec $real_git "\$@"
EOF
chmod +x "$work/bin"/*

# --- bench-hash.sh: REQ-001-PRS-F002 ------------------------------------
echo "== bench-hash.sh (REQ-001-PRS-F002)"
fresh
base=$(scripts/bench-hash.sh --tag)
tag_moves() { # <yes|no> <description> <file> <sed expression>
  cp "$3" "$work/saved"
  edit "$3" "$4"
  local now
  now=$(scripts/bench-hash.sh --tag)
  cp "$work/saved" "$3"
  if [[ ("$1" == yes && "$now" != "$base") || ("$1" == no && "$now" == "$base") ]]; then
    ok "tag $([[ $1 == yes ]] && echo changes || echo stays): $2"
  else bad "tag $([[ $1 == yes ]] && echo "doesn't change" || echo changes): $2"; fi
}
# REQ-001-D014
tag_moves yes "an app pin" apps.json "s/\"$pin_re\"/\"$pin_next\"/"
# REQ-001-D015
tag_moves yes "a build.env setting" build.env 's/^BENCH_BUILD=.*/BENCH_BUILD=9/'
# REQ-001-D016
tag_moves yes "a Containerfile line" Containerfile 's/^USER frappe$/USER  frappe/'
# REQ-001-D017
tag_moves yes "a Containerfile parser directive" Containerfile '1s/dockerfile:1/dockerfile:1.12/'
# REQ-001-D018
tag_moves yes "a scripts/build.sh line" scripts/build.sh 's/--provenance=false/--provenance=true/'
# REQ-001-D019
tag_moves yes "a file in resources/" resources/start.sh '$a# x'
# REQ-001-D020
tag_moves yes "a notice the image carries" LICENSES/saxonche/saxon/JLINE2.txt '$a x'
tag_moves no "another licence file" LICENSES/frappe_docker-MIT.txt '$a x'
# REQ-001-D021
tag_moves no "a Containerfile comment" Containerfile '5s/$/ x/'
tag_moves no "a scripts/build.sh comment" scripts/build.sh '2s/$/ x/'
tag_moves no "a build.env comment" build.env '1s/$/ x/'
# REQ-001-D022
tag_moves no "the README" README.md '1s/$/ x/'
# REQ-001-D024
tag_moves no "a workflow" .github/workflows/build.yml '1s/$/ x/'
# REQ-001-D023
tag_moves no "a check" scripts/check-pins.sh '2s/$/ x/'
# REQ-001-D013
erpnext_pin=$(jq -r '.[0].branch' apps.json)
[[ "${base%-*}" == "${erpnext_pin#v}" && "${base##*-}" =~ ^[0-9a-f]{16}$ ]] && ok "tag is <ERPNext version>-<16 hex>: $base" || bad "tag format: $base"

# --- build.sh: the platform and its tag (ADR-007) -----------------------
echo "== build.sh"
fresh
echo missing > "$STUB/docker" # a build succeeds
builds() { # <description> <platform> <image reference> [VAR=value...]
  rm -f "$STUB/docker-calls"
  : > "$work/outputs"
  expect 0 "$1" env -u ARCH -u PREFIX "${@:4}" GITHUB_OUTPUT="$work/outputs" scripts/build.sh x/y
  out=$(cat "$STUB/docker-calls")
  has "  for $2" "--platform $2 "
  has "  as $3" " -t $3 ."
  [[ "$(cat "$work/outputs")" == "ref=$3" ]] && ok "  and says so" || bad "  outputs: $(cat "$work/outputs")"
}
builds "a build is for amd64" linux/amd64 "x/y:$base"
builds "a pull request's build" linux/amd64 "x/y:pr-$base" PREFIX=pr-
builds "an arm64 build has a tag of its own" linux/arm64 "x/y:$base-arm64" ARCH=arm64
rm -f "$STUB/docker-calls"
expect 2 "another platform is refused" env ARCH=riscv64 scripts/build.sh x/y
[[ ! -e "$STUB/docker-calls" ]] && ok "  builds nothing" || bad "  docker calls: $(cat "$STUB/docker-calls")"

# --- check-pins.sh: REQ-001-PRS-F001, REQ-001-PRS-F010 ------------------
echo "== check-pins.sh (REQ-001-PRS-F001, REQ-001-PRS-F010)"
fresh
pins() { # <exit code> <description> <file> <sed expression> [expected message]
  cp "$3" "$work/saved"
  edit "$3" "$4"
  expect "$1" "$2" scripts/check-pins.sh
  [[ -z "${5:-}" ]] || has "  names it: $5" "$5"
  cp "$work/saved" "$3"
}
# REQ-001-D012
expect 0 "the checkout passes" scripts/check-pins.sh
# REQ-001-D001
pins 1 "an app on a branch" apps.json "0,/\"$pin_re\"/s//\"main\"/" "pinned to 'main'"
# REQ-001-D002
pins 1 "a short commit pin" apps.json "0,/\"$pin_re\"/s//\"abc1234\"/" "pinned to 'abc1234'"
# REQ-001-D006
pins 1 "ERPNext on a commit" apps.json '0,/"v16\.[0-9]*\.[0-9]*"/s//"0123456789012345678901234567890123456789"/' "erpnext must be pinned"
# REQ-001-D004
pins 1 "ERPNext not first" apps.json '0,/frappe\/erpnext/s//frappe\/erpnext_x/' "first apps.json entry must be https://github.com/frappe/erpnext"
# REQ-001-D005
pins 1 "an app twice, differing in case" apps.json "s|\"$app_url\"|\"${app_url^^}\"},{\"url\": \"$app_url\", \"branch\": \"$pin\"|" "more than once: ${app_url,,}"
# REQ-001-D007
pins 1 "Frappe not an exact tag" build.env 's/^FRAPPE_BRANCH=.*/FRAPPE_BRANCH=version-16/' "FRAPPE_BRANCH='version-16' is not an exact"
for image in BASE BUILD; do
  # REQ-001-D008
  pins 1 "$image image not an exact tag" build.env "s/^${image}_TAG=.*/${image}_TAG=version-16/" "${image}_TAG='version-16' is not an exact"
  # REQ-001-D009
  pins 1 "$image image without a digest" build.env "s/^${image}_DIGEST=.*/${image}_DIGEST=v16/" "${image}_DIGEST='v16' is not a sha256"
done
# REQ-001-D010
pins 1 "Frappe and ERPNext of different majors" build.env 's/^FRAPPE_BRANCH=.*/FRAPPE_BRANCH=v15.90.0/' "Frappe v15.90.0 and ERPNext $(jq -r '.[0].branch' apps.json) are different major versions"
# REQ-001-D011
pins 1 "an app of another major than Frappe" apps.json "s/\"$pin_re\"/\"v1.0.0\"/" "$app v1.0.0 is not of Frappe's major"
# REQ-001-D088
pins 1 "a README version that differs" README.md "/\\[$app\\]/s/| \`$pin_re\` |/| \`${pin}x\` |/" "lacks $app"
# REQ-001-D089
pins 1 "a README version of Frappe that differs" README.md '/^| \[frappe\]/s/| `v[0-9.]*` |/| `v16.0.0` |/' "lacks frappe"
# REQ-001-D090
for image in base build; do
  pins 1 "a README version of frappe/$image that differs" README.md "s/\`frappe\\/$image:v[0-9.]*\`/\`frappe\\/$image:v16.0.0\`/" "doesn't name frappe/base"
done
# REQ-001-D091
pins 1 "a README frappe_docker that differs" README.md 's/from frappe_docker `v[^`]*`/from frappe_docker `v4.0.0`/' "doesn't name frappe_docker"
# REQ-001-D092
pins 1 "an app missing from the README" README.md '/\[simple_subscription\]/d' "simple_subscription"
# REQ-001-D093
pins 1 "an app only the README has" README.md '/\[simple_subscription\]/a | [gone](https://github.com/x/gone) | `v16.0.0` | MIT | Gone |' "table has"
jq '. + [{"url": "https://github.com/alyf-de/erpnext_pdf-on-submit", "branch": "0123456789abcdef0123456789abcdef01234567"}]' apps.json > "$work/a" && cp "$work/a" apps.json
edit README.md '/\[simple_subscription\]/a | [erpnext_pdf_on_submit](https://github.com/alyf-de/erpnext_pdf-on-submit) | `0123456789abcdef0123456789abcdef01234567` | GPL-3.0 | PDF |'
# REQ-001-D003
expect 0 "an app on a full commit SHA, its name with a hyphen" scripts/check-pins.sh
pins 1 "the README names it by its repository" README.md 's/| \[erpnext_pdf_on_submit\]/| [erpnext_pdf-on-submit]/' "lacks erpnext_pdf_on_submit"

# --- tag-status.sh: REQ-001-PRS-F003 ------------------------------------
echo "== tag-status.sh (REQ-001-PRS-F003)"
echo exists > "$STUB/docker"
expect 0 "an existing tag" "$root/scripts/tag-status.sh" x:1
has "  reports exists" exists
echo missing > "$STUB/docker"
expect 0 "a missing tag" "$root/scripts/tag-status.sh" x:1
has "  reports missing" missing
echo error > "$STUB/docker"
# REQ-001-D030
expect 2 "a failing lookup fails closed" "$root/scripts/tag-status.sh" x:1
grep -qx missing <<<"$out" && bad "  reported missing" || ok "  never reports missing"

# --- build.yml, "Tag status" and "Push": REQ-001-PRS-F003, REQ-001-PRS-F005
echo "== build.yml, Tag status and Push (REQ-001-PRS-F003, REQ-001-PRS-F005)"
fresh
git update-ref refs/remotes/origin/main HEAD
step_of build.yml "Tag status" > "$work/tag-status"
step_of build.yml Push > "$work/push"
[[ -s "$work/tag-status" && -s "$work/push" ]] || bad "build.yml has no step \"Tag status\" or \"Push\""
tag=$(scripts/bench-hash.sh --tag)
decides() { # <description> <event> <branch's repository> <git ref> <published tags> <wanted outputs>
  : > "$STUB/refs"; : > "$work/outputs"
  local published
  for published in $5; do echo "x/y:$published" >> "$STUB/refs"; done
  expect 0 "$1" env IMAGE=x/y EVENT="$2" HEAD_REPO="$3" BASE_REF=main GITHUB_REPOSITORY=own/repo \
    GITHUB_REF="$4" GITHUB_OUTPUT="$work/outputs" bash -eo pipefail "$work/tag-status"
  local got
  got=$(sed 's/^ref=x\/y:/ref=/; s/^published=x\/y:/published=/' "$work/outputs" | tr '\n' ' ')
  [[ "$got" == "$6 " ]] && ok "  $6" || bad "  got: $got, wanted: $6"
}
echo refs > "$STUB/docker"
# REQ-001-D048
decides "main, new inputs" push "" refs/heads/main "" "ref=$tag build=true push=true test=true published="
# REQ-001-D025
decides "main, a published tag" push "" refs/heads/main "$tag" "ref=$tag build=false push=false test=false published="
# REQ-001-D048
decides "a manual run on main, new inputs" workflow_dispatch "" refs/heads/main "" "ref=$tag build=true push=true test=true published="
# REQ-001-D051
decides "a manual run on a branch" workflow_dispatch "" refs/heads/x "" "ref=$tag build=true push=false test=true published="
decides "a manual run on a branch, a published tag" workflow_dispatch "" refs/heads/x "$tag" "ref=$tag build=true push=false test=true published="
# REQ-001-D049
decides "a pull request from a branch" pull_request own/repo refs/pull/1/merge "" "ref=pr-$tag build=true push=true test=true published="
# REQ-001-D050
decides "a pull request from a fork" pull_request fork/repo refs/pull/1/merge "" "ref=pr-$tag build=true push=false test=true published="
# REQ-001-D026
decides "a pull request whose pr- tag is published" pull_request own/repo refs/pull/1/merge "pr-$tag" "ref=pr-$tag build=false push=false test=false published="
edit README.md '1s/$/ x/'; commit "docs only"
# REQ-001-D052, REQ-001-D047
decides "a pull request that changes only docs" pull_request own/repo refs/pull/1/merge "$tag" "ref=pr-$tag build=false push=false test=false published="
edit scripts/smoke-test-image.py '1s/$/ x/'; commit "a test"
# REQ-001-D046
decides "a pull request that changes a test, main's image" pull_request own/repo refs/pull/1/merge "$tag" "ref=pr-$tag build=false push=false test=true published=$tag"
decides "a pull request that changes a test, its pr- image" pull_request own/repo refs/pull/1/merge "pr-$tag" "ref=pr-$tag build=false push=false test=true published=pr-$tag"
echo error > "$STUB/docker"
# REQ-001-D029
expect fail "a failed lookup stops the run" env IMAGE=x/y EVENT=push HEAD_REPO="" BASE_REF="" GITHUB_REPOSITORY=own/repo \
  GITHUB_REF=refs/heads/main GITHUB_OUTPUT="$work/outputs2" bash -eo pipefail "$work/tag-status"
[[ ! -s "$work/outputs2" ]] && ok "  decides nothing" || bad "  outputs: $(cat "$work/outputs2")"
# What the outputs decide: the conditions of the jobs and steps.
for want in "  build:|if: needs.check.outputs.test == 'true'" "      - name: Build|if: env.BUILD == 'true'" "      - name: Push|if: env.PUSH == 'true'"; do
  grep -qxF -- "${want#*|}" <<<"$(grep -xF -A4 -- "${want%%|*}" "$root/.github/workflows/build.yml" | sed 's/^ *//')" &&
    ok "  ${want%%|*} runs ${want#*|}" || bad "  ${want%%|*} lacks ${want#*|}"
done
pushes() { # <exit code> <description> <docker stub> <pushed: yes|no>
  echo "$3" > "$STUB/docker"; rm -f "$STUB/docker-calls"
  expect "$1" "$2" env REF="x/y:$tag" GITHUB_OUTPUT="$work/outputs" GITHUB_STEP_SUMMARY=/dev/null bash -eo pipefail "$work/push"
  [[ "$(grep '^push ' "$STUB/docker-calls")" == "$([[ $4 == no ]] || echo "push x/y:$tag")" ]] &&
    ok "  pushed: $4" || bad "  docker calls: $(tr '\n' ';' < "$STUB/docker-calls")"
}
# REQ-001-D048, REQ-001-D049
pushes 0 "a tag that is still missing is pushed" missing yes
# REQ-001-D027
pushes fail "a tag published in the meantime isn't" exists no
# REQ-001-D028
pushes fail "a tag whose lookup fails isn't" error no

# --- tests-changed.sh ---------------------------------------------------
echo "== tests-changed.sh"
fresh
git branch -q base
changed() { # <exit code> <description> <file> <sed expression>
  git checkout -q -B pr base && edit "$3" "$4" && commit "$2"
  expect "$1" "$2" scripts/tests-changed.sh base
}
# REQ-001-D047
changed 1 "a README change isn't a test change" README.md '1s/$/ x/'
# REQ-001-D046
for file in smoke-test.sh smoke-test-image.py site-test.sh site-test-site.py site-test.compose.yaml; do
  changed 0 "scripts/$file" "scripts/$file" '2s/$/ x/'
done
for name in mariadb redis; do
  changed 0 "the site test's $name" tools/Dockerfile "s/^FROM \(.*\)@sha256:[0-9a-f]* AS $name\$/FROM \1@sha256:$(printf %064d 0) AS $name/"
done
# REQ-001-D047
changed 1 "a lint tool isn't" tools/Dockerfile 's/^FROM \(.*\)@sha256:[0-9a-f]* AS trivy/FROM \1@sha256:0000000000000000000000000000000000000000000000000000000000000000 AS trivy/'
expect 2 "an unknown base fails" scripts/tests-changed.sh no-such-ref

# --- lint.sh ------------------------------------------------------------
echo "== lint.sh"
fresh
echo exists > "$STUB/docker"
rm -f "$STUB/docker-calls"
expect 0 "every linter passes, without a token" env -u ZIZMOR_GITHUB_TOKEN scripts/lint.sh
out=$(grep zizmor "$STUB/docker-calls")
has "  zizmor offline" " --offline "
rm -f "$STUB/docker-calls"
expect 0 "with a token" env ZIZMOR_GITHUB_TOKEN=a-secret scripts/lint.sh
out=$(cat "$STUB/docker-calls")
lacks "  zizmor online" "--offline"
lacks "  the token isn't on the command line" "a-secret"
[[ $(grep -c -- '-e ZIZMOR_GITHUB_TOKEN' <<<"$out") == 1 ]] && ok "  only zizmor gets it" || bad "  -e ZIZMOR_GITHUB_TOKEN: $out"
# A worktree's Git directory lies outside it: without it gitleaks scans nothing.
git worktree add -q --detach "$work/worktree"
rm -f "$STUB/docker-calls"
expect 0 "in a worktree" env -C "$work/worktree" scripts/lint.sh
out=$(grep gitleaks "$STUB/docker-calls" | grep -v -- '--entrypoint')
has "  gitleaks gets the Git directory" "-v $work/repo/.git:$work/repo/.git:ro "
has "  and scans the worktree" " git --no-banner --redact $work/worktree"
out=$(grep gitleaks "$STUB/docker-calls" | grep -- '--entrypoint git')
has "  and so does Git, which fails where it can't read them" "-v $work/repo/.git:$work/repo/.git:ro "
git worktree remove --force "$work/worktree"
echo error > "$STUB/docker"
expect 1 "a failing linter fails the run" scripts/lint.sh

# --- check-specs.sh -----------------------------------------------------
echo "== check-specs.sh"
fresh
spec=docs/specs/req-001-bench-image.md
expect 0 "the checkout passes" scripts/check-specs.sh
specs() { # <description> <file> <sed expression> <expected message>
  cp "$2" "$work/saved"
  edit "$2" "$3"
  expect 1 "$1" scripts/check-specs.sh
  has "  says so: $4" "$4"
  cp "$work/saved" "$2"
}
key=REQ-001-D # not a citation of a case
specs "a case without a key" $spec 's/^- D001 /- /' "without a key"
specs "a key given twice" $spec 's/^- D002 /- D001 /' "given twice: D001"
specs "a key not below Next case key" $spec 's/| D[0-9]* |$/| D002 |/' "D002 isn't below"
specs "a header without Next case key" $spec '/Next case key/d' "no 'Next case key'"
specs "a case no test cites" tests/scripts.sh "s/${key}001\\b/x/" "no test cites ${key}001"
specs "a cited case the spec doesn't have" README.md "1s/\$/ ${key}999/" "in no spec: ${key}999"
specs "a cited requirement the spec doesn't have" README.md '1s/$/ REQ-001-PRS-''F999/' "in no spec: REQ-001-PRS-""F999"
specs "a range of IDs" README.md '1s/$/ REQ-001-PRS-F001 to ''PRS-F003/' "as a range"
specs "a spec that names a test" $spec 's/^- Verification: test$/- Verification: test (`tests\/scripts.sh`)/' "names a test"

# --- fixable.sh ---------------------------------------------------------
echo "== fixable.sh"
# finding <severity> <package> <installed> <fixed> <id> [path]
finding() { jq -nc '$ARGS.positional as $a | {Severity: $a[0], PkgName: $a[1], InstalledVersion: $a[2], FixedVersion: $a[3], VulnerabilityID: $a[4], PkgPath: ($a[5] // null)}' --args "$@"; }
bench=home/frappe/frappe-bench/apps
jq -n --argjson os "[$(finding HIGH openssl 3.0 3.1 CVE-1),$(finding CRITICAL zlib 1.0 "" CVE-2),$(finding MEDIUM bash 5.0 5.1 CVE-3)]" \
  --argjson py "[$(finding HIGH setuptools 70.3.0 78.1.1 CVE-4)]" \
  --argjson node "[$(finding HIGH ws 8.11.0 8.17.1 CVE-5 $bench/frappe/node_modules/ws/package.json),$(finding HIGH ws 8.11.0 8.21.0 CVE-6 $bench/frappe/node_modules/a/node_modules/ws/package.json),$(finding HIGH tar 7.5.22 7.5.24 CVE-7 home/frappe/.nvm/versions/node/v24/lib/node_modules/npm/node_modules/tar/package.json)]" \
  --argjson go "[$(finding CRITICAL stdlib v1.19 1.19.1 CVE-8)]" '{Results: [
    {Class: "os-pkgs", Type: "debian", Target: "x (debian 12)", Vulnerabilities: $os},
    {Class: "lang-pkgs", Type: "python-pkg", Target: "Python", Vulnerabilities: $py},
    {Class: "lang-pkgs", Type: "node-pkg", Target: "Node.js", Vulnerabilities: $node},
    {Class: "lang-pkgs", Type: "gobinary", Target: "'$bench'/frappe/node_modules/esbuild/bin/esbuild", Vulnerabilities: $go}]}' > "$work/trivy.json"
expect 0 "a report with findings" "$root/scripts/fixable.sh" "$work/trivy.json"
# REQ-001-D085
has "  counts the packages, and those a rebuild can update" "Packages: 5. A rebuild can update 2 of them"
# REQ-001-D082
has "  a Debian package" "| openssl | 3.0 | Debian | 0 | 1 |"
has "  a Python package" "| setuptools | 70.3.0 | Python | 0 | 1 |"
has "  an app's Node package, its copies in one row" "| ws | 8.11.0 | app frappe | 0 | 2 |"
has "  npm's own" "| tar | 7.5.22 | frappe/base (Node.js) | 0 | 1 |"
has "  a Go binary by its file" "| esbuild (stdlib) | v1.19 | app frappe | 1 | 0 |"
# REQ-001-D084
lacks "  nothing without a fix" zlib
lacks "  nothing below high" bash
# REQ-001-D083
[[ $(grep -m1 -A1 '^|:--' <<<"$out" | tail -1) == "| esbuild"* ]] && ok "  the critical one first" || bad "  order: $out"
echo '{"Results": [{"Class": "os-pkgs", "Type": "debian", "Target": "x"}]}' > "$work/trivy.json"
# REQ-001-D086
expect 0 "a report without findings" "$root/scripts/fixable.sh" "$work/trivy.json"
has "  says none" "None."
# REQ-001-D087
for broken in '{"Results": []}' '{}' ''; do
  echo "$broken" > "$work/trivy.json"
  expect fail "no results in the report (${broken:-empty}) fails" "$root/scripts/fixable.sh" "$work/trivy.json"
done

# --- release.sh --dry-run: REQ-001-PRS-F012 -----------------------------
echo "== release.sh (REQ-001-PRS-F012)"
fresh
old=$(scripts/bench-hash.sh --tag)
git rev-parse HEAD > "$STUB/rev-$old"
git tag "$old"
edit apps.json "s/\"$pin_re\"/\"$pin_next\"/"
edit build.env 's/^BENCH_BUILD=.*/BENCH_BUILD=2/'
edit build.env "s/^BASE_DIGEST=.*/BASE_DIGEST=sha256:$(printf %064d 1)/"
jq '. + [{"url": "https://github.com/example/an-added-app.git", "branch": "v0.1.0"}]' apps.json > "$work/a" && cp "$work/a" apps.json
commit bump
new=$(scripts/bench-hash.sh --tag)
git rev-parse HEAD > "$STUB/rev-$new"
printf '%s\n' "$old" "$new" "pr-$new" "sha256-abc" > "$STUB/tags"
expect 0 "notes for a new tag" scripts/release.sh "$new" --dry-run
# REQ-001-D103
has "  the image with its digest" "erpnext-zoo:$new@sha256:$new"
# REQ-001-D104
has "  the previous release" "### Versions since $old"
[[ "$(sed -n '/^### Versions since/,/^$/!d; /^| /p' <<<"$out"; sed -n '/^| [a-zA-Z]/p' <<<"$out" | cut -d' ' -f2 | sort | tr '\n' ' ')" == "$(printf '%s\n' "$app" BENCH_BUILD an_added_app frappe/base | sort | tr '\n' ' ')" ]] &&
  ok "  no pin that didn't change" || bad "  rows: $(grep '^| ' <<<"$out")"
has "  the changed app pin" "| $app | \`$pin\` | \`$pin_next\` |"
has "  the changed BENCH_BUILD" '| BENCH_BUILD | `1` | `2` |'
has "  a base image pushed again under its tag" "@$(printf %012d 0)\` |"
has "  an added app by its app's name (\"-\" as \"_\")" '| an_added_app | – | `v0.1.0` |'
# REQ-001-D103
has "  the attestation check" "--repo Interlusion/erpnext-zoo --source-ref refs/heads/main"
lacks "  no app is called new or removed but the added one" "is removed**"
# REQ-001-D105
has "  says an added app needs install-app" '**an_added_app is new**: `bench migrate` does not install it.'
# REQ-001-D107
has "  links the steps for a site" "building-on-the-image.md#6-move-to-a-new-tag"
anchor=$(sed -n 's/^## \(6\. Move to a new tag\)$/\1/p' docs/guides/building-on-the-image.md)
[[ -n "$anchor" ]] && ok "  the guide has that section" || bad "  the guide has no section \"6. Move to a new tag\""
expect 2 "a mistyped --dry-run" scripts/release.sh "$new" --dryrun
rm -f "$STUB"/{released,unattested,created}
# REQ-001-D101, REQ-001-D114
expect 0 "a tag with both attestations" scripts/release.sh "$new"
grep -qF -- "release create $new " "$STUB/created" 2>/dev/null && grep -qF -- "--latest=true" "$STUB/created" &&
  ok "  is released, as the latest" || bad "  gh got: $(cat "$STUB/created" 2>/dev/null)"
grep -qF -- "--target $(git rev-parse HEAD) --title $new " "$STUB/created" && ok "  named like it, on the commit it was built from" || bad "  gh got: $(cat "$STUB/created")"
# REQ-001-D108
grep -qF -- "--generate-notes" "$STUB/created" && grep -qF -- "--notes-start-tag $old" "$STUB/created" &&
  ok "  with the pull requests since the previous release" || bad "  gh got: $(cat "$STUB/created")"
# REQ-001-D111
for type in slsa.dev/provenance cyclonedx.org/bom; do
  rm -f "$STUB/created"; echo "$type" > "$STUB/unattested"
  expect 1 "a tag without a verifiable $type attestation" scripts/release.sh "$new"
  [[ ! -f "$STUB/created" ]] && ok "  gets no release" || bad "  gh got: $(cat "$STUB/created")"
done
rm -f "$STUB/unattested"; touch "$STUB/released"
# REQ-001-D113
expect 0 "a tag that has a release" scripts/release.sh "$new"
[[ ! -f "$STUB/created" ]] && ok "  is left alone" || bad "  gh got: $(cat "$STUB/created")"
rm -f "$STUB/released"
jq 'map(select(.url | endswith("an-added-app.git") | not))' apps.json > "$work/a" && cp "$work/a" apps.json
git tag "$new"; commit "drop an app"
third=$(scripts/bench-hash.sh --tag); git rev-parse HEAD > "$STUB/rev-$third"
rm -f "$STUB/created"
# REQ-001-D114
expect 0 "a tag whose inputs main has left" scripts/release.sh "$new"
grep -qF -- "--target $(cat "$STUB/rev-$new") " "$STUB/created" && ok "  on its own commit, not main's last" || bad "  gh got: $(cat "$STUB/created")"
grep -qF -- "--latest=false" "$STUB/created" && ok "  isn't the latest" || bad "  gh got: $(cat "$STUB/created")"
# REQ-001-D106
expect 0 "notes for a tag that drops an app" scripts/release.sh "$third" --dry-run
has "  say to uninstall it first" '**an_added_app is removed**: uninstall it from each site with the old image'
echo "0000000000000000000000000000000000000000" > "$STUB/rev-$new"
# REQ-001-D112
expect 1 "an image built from a commit outside the history" scripts/release.sh "$new" --dry-run
git -c user.name=t -c user.email=t@t commit-tree -m x 'HEAD^{tree}' > "$STUB/rev-$new"
expect 1 "  also when the clone has it" scripts/release.sh "$new" --dry-run
# REQ-001-D109
expect 2 "a pr- tag gets no release" scripts/release.sh "pr-$new" --dry-run

# --- prev-tag.sh: REQ-001-PRS-F013 --------------------------------------
echo "== prev-tag.sh (REQ-001-PRS-F013)"
fresh
first=$(scripts/bench-hash.sh --tag)
edit build.env 's/^BENCH_BUILD=.*/BENCH_BUILD=2/'
commit bump
second=$(scripts/bench-hash.sh --tag)
edit build.env 's/^BENCH_BUILD=.*/BENCH_BUILD=3/'
commit bump
third=$(scripts/bench-hash.sh --tag)
decoy="${first%-*}-ffffffffffffffff" # same ERPNext version, sorts last, in no commit
prev_is() { # <description> <wanted tag, or nothing>
  if [[ "$out" == "$2" ]]; then ok "  $1"; else bad "  $1: got '$out', wanted '$2'"; fi
}
printf '%s\n' "$first" "$second" "$decoy" "pr-$third" > "$STUB/tags"
# REQ-001-D117
expect 0 "the first parent's tag, published" scripts/prev-tag.sh "pr-$third"
prev_is "is it, not the last by version" "$second"
printf '%s\n' "$first" "$decoy" > "$STUB/tags"
# REQ-001-D118
expect 0 "the first parent's tag unpublished" scripts/prev-tag.sh "$third"
prev_is "the published one before it" "$first"
printf '%s\n' "$first" "$second" "$third" "$decoy" > "$STUB/tags"
edit README.md '1s/$/ x/'
commit "same inputs"
# REQ-001-D119
expect 0 "a change that keeps the tag" scripts/prev-tag.sh "$third"
prev_is "the tag before it, not itself" "$second"
# A merged branch whose own commit has a published tag, which main never had.
git checkout -q -b side && edit build.env 's/^BENCH_BUILD=.*/BENCH_BUILD=7/' && commit side
side=$(scripts/bench-hash.sh --tag)
git checkout -q main && edit build.env 's/^BENCH_BUILD=.*/BENCH_BUILD=4/' && commit "after the branch"
git -c user.name=t -c user.email=t@t merge -q -s ours -m merge side
printf '%s\n' "$first" "$side" > "$STUB/tags"
# REQ-001-D117
expect 0 "a merged branch's tag" scripts/prev-tag.sh "$third"
prev_is "is passed over" "$first"
printf '%s\n' "$first" "$second" "$third" "$decoy" > "$STUB/tags"
git clone -q --depth 2 "file://$PWD" "$work/shallow"
# REQ-001-D140
expect 2 "a shallow clone without a published tag fails" "$work/shallow/scripts/prev-tag.sh" "$third"
rm -rf "$work/shallow"
printf '%s\n' "$third" "$decoy" > "$STUB/tags"
# REQ-001-D120
expect 0 "no published tag in the history" scripts/prev-tag.sh "$third"
prev_is "prints nothing" ""
printf '%s\n' "$third" "pr-$third" > "$STUB/tags"
# REQ-001-D120
expect 0 "no other main tag" scripts/prev-tag.sh "$third"
prev_is "prints nothing" ""
touch "$STUB/curl-fail"
# REQ-001-D140
expect 2 "a failed registry lookup fails" scripts/prev-tag.sh "$third"
rm -f "$STUB/curl-fail"

# --- delete-pr-images.sh: REQ-001-PRS-F011 ------------------------------
echo "== delete-pr-images.sh (REQ-001-PRS-F011)"
older=$(date -u -d "31 days ago" +%Y-%m-%dT%H:%M:%SZ) younger=$(date -u -d "29 days ago" +%Y-%m-%dT%H:%M:%SZ)
cat > "$STUB/versions" <<EOF
[{"id": 1, "name": "sha256:01", "updated_at": "$older", "metadata": {"container": {"tags": ["pr-16.0.0-a"]}}},
 {"id": 2, "name": "sha256:02", "updated_at": "2020-01-01T00:00:00Z", "metadata": {"container": {"tags": ["sha256-01"]}}},
 {"id": 3, "name": "sha256:03", "updated_at": "2020-01-01T00:00:00Z", "metadata": {"container": {"tags": []}}},
 {"id": 4, "name": "sha256:04", "updated_at": "2020-01-01T00:00:00Z", "metadata": {"container": {"tags": []}}},
 {"id": 5, "name": "sha256:05", "updated_at": "$younger", "metadata": {"container": {"tags": ["pr-16.0.0-b"]}}},
 {"id": 6, "name": "sha256:06", "updated_at": "2020-01-01T00:00:00Z", "metadata": {"container": {"tags": ["16.0.0-c"]}}},
 {"id": 7, "name": "sha256:07", "updated_at": "2020-01-01T00:00:00Z", "metadata": {"container": {"tags": ["sha256-06"]}}},
 {"id": 8, "name": "sha256:08", "updated_at": "2020-01-01T00:00:00Z", "metadata": {"container": {"tags": ["pr-16.0.0-c", "16.0.0-d"]}}}]
EOF
echo '{"manifests": [{"digest": "sha256:03"}, {"digest": "sha256:04"}]}' > "$STUB/index-sha256:02"
echo '{"manifests": [{"digest": "sha256:04"}]}' > "$STUB/index-sha256:07"
rm -f "$STUB/deleted"
# REQ-001-D095, REQ-001-D096, REQ-001-D097, REQ-001-D098
expect 0 "deletes old pr- images" "$root/scripts/delete-pr-images.sh"
deleted=$(sort -n "$STUB/deleted" 2>/dev/null | sed 's|.*/||' | tr '\n' ' ')
[[ "$deleted" == "1 2 3 " ]] && ok "  the image, its referrers index and its attestation (ids 1 2 3)" ||
  bad "  deleted ids: ${deleted:-none}, wanted 1 2 3"
# REQ-001-D097
has "  warns about a pr- tag next to a main tag" "Skipping sha256:08"
rm -f "$STUB/deleted"
touch "$STUB/gh-fail"
# REQ-001-D099
expect fail "a failed lookup stops the run" "$root/scripts/delete-pr-images.sh"
[[ ! -f "$STUB/deleted" ]] && ok "  nothing deleted" || bad "  deleted: $(cat "$STUB/deleted")"
rm -f "$STUB/gh-fail"
mv "$STUB/index-sha256:07" "$work/index"; echo "not a manifest" > "$STUB/index-sha256:07"
# REQ-001-D100
expect fail "a failed manifest lookup stops the run" "$root/scripts/delete-pr-images.sh"
[[ ! -f "$STUB/deleted" ]] && ok "  nothing deleted" || bad "  deleted: $(cat "$STUB/deleted")"
mv "$work/index" "$STUB/index-sha256:07"

# --- check-updates.sh --fail: REQ-001-PRS-F006 --------------------------
echo "== check-updates.sh (REQ-001-PRS-F006)"
fresh
current() { # every remote at the pins of the checkout
  rm -f "$STUB"/remote-*
  jq -r '.[] | [(.url | sub("/+$"; "") | sub("\\.git$"; "") | split("/") | last), .branch] | @tsv' apps.json |
    while IFS=$'\t' read -r repo tag; do echo "$tag" > "$STUB/remote-$repo"; done
  sed -n 's/^FRAPPE_BRANCH=//p' build.env > "$STUB/remote-frappe"
  sed -n 's/^# Based on frappe_docker \(v[^ ]*\) .*/\1/p' Containerfile > "$STUB/remote-frappe_docker"
  rm -f "$STUB"/hub-base-* "$STUB"/hub-build-*
  sed -n 's/^BASE_DIGEST=//p' build.env > "$STUB/hub-base-$(sed -n 's/^BASE_TAG=//p' build.env)"
  sed -n 's/^BUILD_DIGEST=//p' build.env > "$STUB/hub-build-$(sed -n 's/^BUILD_TAG=//p' build.env)"
}
released() { date -u -d "$1 days ago" +%s > "$STUB/released-at"; } # the ERPNext pin
erpnext=$(jq -r '.[0].branch' apps.json)
newer=$(awk -F. '{ printf "%s.%s.%d", $1, $2, $3 + 1 }' <<<"$erpnext")
current; released 3
expect 0 "everything current" scripts/check-updates.sh --fail
# REQ-001-D054
while read -r name; do
  has "  lists $name" "| $name | v"
done < <(printf '%s\n' frappe "frappe/base image" "frappe/build image" frappe_docker
  jq -r '.[].url | sub("/+$"; "") | sub("\\.git$"; "") | split("/") | last | gsub("-"; "_")' apps.json)
# REQ-001-D055
for image in base build; do
  digest=$(sed -n "s/^${image^^}_DIGEST=sha256:\\(.\\{12\\}\\).*/\\1/p" build.env)
  has "  lists frappe/$image's digest and its tag's" "digest | $digest | $digest |"
done
echo "v$(( ${pin_major#v} + 1 )).0.0" >> "$STUB/remote-$app"
# REQ-001-D056
expect 0 "a release of the next major isn't an update" scripts/check-updates.sh --fail
has "  lists the latest of the pinned one" "| $app | $pin | $pin |  |"
current
# Whole rows: the pin, and the latest release where it is newer.
frappe_pin=$(cat "$STUB/remote-frappe") docker_pin=$(cat "$STUB/remote-frappe_docker") base_pin=$(sed -n 's/^BASE_TAG=//p' build.env)
echo "$pin_major.99.0" >> "$STUB/remote-frappe"; echo v4.99.0+f16 >> "$STUB/remote-frappe_docker"; echo "$pin_major.98.0" > "$STUB/hub-latest"
# REQ-001-D054
expect 0 "newer releases of what follows ERPNext aren't due" scripts/check-updates.sh --fail
has "  lists Frappe's" "| frappe | $frappe_pin | $pin_major.99.0 | update |"
has "  lists frappe_docker's" "| frappe_docker | $docker_pin | v4.99.0+f16 | update |"
for image in base build; do has "  lists frappe/$image's" "| frappe/$image image | $base_pin | $pin_major.98.0 | update |"; done
rm -f "$STUB/hub-latest"; current
jq --arg u "$app_url" 'map(if .url == $u then .branch = "0123456789abcdef0123456789abcdef01234567" else . end)' apps.json > "$work/a" && cp "$work/a" apps.json
# REQ-001-D146
expect 0 "an app on a commit isn't due" scripts/check-updates.sh --fail
has "  is listed for checking by hand" "| $app | 0123456789ab (commit) | - | check by hand |"
git reset -q --hard
echo "$pin_major.99.0" >> "$STUB/remote-$app"
# REQ-001-D060
expect 1 "an app with a newer release is due" scripts/check-updates.sh --fail
has "  marks it due" "| $app | $pin | $pin_major.99.0 | update (due) |"
current; echo "$newer" >> "$STUB/remote-erpnext"; released 30
# REQ-001-D061
expect 0 "a newer ERPNext with a pin of 30 days is listed, not due" scripts/check-updates.sh --fail
has "  lists it" "update (pin is 30 days old)"
released 31
# REQ-001-D062
expect 1 "a newer ERPNext with a pin older than 30 days is due" scripts/check-updates.sh --fail
rm -f "$STUB/released-at"
# REQ-001-D064
expect 2 "a failed lookup of the pin's age fails" scripts/check-updates.sh --fail
has "  isn't called due" "update (pin age: lookup failed)"
released 45
touch "$STUB/remote-fail"
# REQ-001-D064
expect 2 "a failed lookup fails" scripts/check-updates.sh --fail
rm -f "$STUB/remote-fail"
echo "no digest" > "$STUB/hub-build-$base_pin"
# REQ-001-D064
expect 2 "a failed lookup of a digest fails" scripts/check-updates.sh --fail
has "  isn't called due" "| - | lookup failed |"
current; released 3
base_tag=$(sed -n 's/^BASE_TAG=//p' build.env)
echo "sha256:$(printf %064d 1)" > "$STUB/hub-base-$base_tag"
# REQ-001-D063
expect 1 "a re-pushed frappe/base is due" scripts/check-updates.sh --fail
has "  says so, with the new digest" "| 000000000000 | update (due: re-pushed) |"

echo "== check-updates.sh --write"
git reset -q --hard
current; echo "$newer" >> "$STUB/remote-erpnext"; echo "$pin_major.99.0" >> "$STUB/remote-$app"; released 45
echo v16.70.0 > "$STUB/frappe-of-erpnext"
edit build.env 's/^BENCH_BUILD=.*/BENCH_BUILD=4/'
expect 1 "due bumps are written" scripts/check-updates.sh --fail --write
has "  says what it bumped" "- erpnext $erpnext → $newer"
# REQ-001-D066
[[ $(jq -r '.[0].branch' apps.json) == "$newer" ]] && ok "  apps.json: erpnext $newer" || bad "  apps.json erpnext: $(jq -r '.[0].branch' apps.json)"
# REQ-001-D065
[[ $(jq -r --arg u "$app_url" '.[] | select(.url == $u) | .branch' apps.json) == "$pin_major.99.0" ]] && ok "  apps.json: $app $pin_major.99.0" || bad "  apps.json $app"
# REQ-001-D066
grep -qx 'FRAPPE_BRANCH=v16.70.0' build.env && grep -qx 'BASE_TAG=v16.70.0' build.env && grep -qx 'BUILD_TAG=v16.70.0' build.env &&
  grep -qx 'BENCH_BUILD=1' build.env && ok "  build.env: Frappe from the provenance, base images, BENCH_BUILD 1" || bad "  build.env: $(grep -E '^(FRAPPE|BASE|BUILD|BENCH)' build.env | tr '\n' ' ')"
for image in BASE BUILD; do
  old_digest=$(git show HEAD:build.env | sed -n "s/^${image}_DIGEST=//p")
  grep -qF "${image}_DIGEST=$old_digest" build.env && bad "  build.env: ${image}_DIGEST unchanged" || ok "  build.env: a new ${image}_DIGEST (scripts/pin-bases.sh)"
done
# REQ-001-D068
expect 0 "the result passes check-pins (README included)" scripts/check-pins.sh
git reset -q --hard; rm -f "$STUB/frappe-of-erpnext"
# REQ-001-D072
expect 1 "ERPNext without a known Frappe pair" scripts/check-updates.sh --fail --write
has "  stays and says why" "erpnext stays at $erpnext"
[[ $(jq -r '.[0].branch' apps.json) == "$erpnext" ]] && ok "  apps.json: erpnext unchanged" || bad "  apps.json erpnext changed"
[[ $(jq -r --arg u "$app_url" '.[] | select(.url == $u) | .branch' apps.json) == "$pin_major.99.0" ]] && ok "  apps.json: $app is bumped" || bad "  apps.json: $app isn't bumped"
expect 0 "  the other bumps still pass check-pins" scripts/check-pins.sh
git reset -q --hard; current; released 3
echo "sha256:$(printf %064d 1)" > "$STUB/hub-base-$base_tag"
# REQ-001-D067
expect 1 "a re-pushed frappe/base is written" scripts/check-updates.sh --fail --write
grep -qx "BASE_DIGEST=sha256:$(printf %064d 1)" build.env && grep -qx "BASE_TAG=$base_tag" build.env &&
  ok "  build.env: the new digest, the same tag" || bad "  build.env: $(grep -E '^BASE_' build.env | tr '\n' ' ')"
has "  says what it bumped" "new digests (re-pushed)"
expect 0 "  the result passes check-pins" scripts/check-pins.sh
# An app whose repository's name has a hyphen: bench names it with "_", and
# the report, the bump and the README row use that name.
read -r hy_repo hy_pin < <(jq -r '[.[1:][] | (.url | sub("/+$"; "") | sub("\\.git$"; "") | split("/") | last) as $repo
  | select(($repo | test("-")) and (.branch | test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))) | [$repo, .branch]][0] | @tsv' apps.json)
if [[ -n "${hy_repo:-}" ]]; then
  hy_app=${hy_repo//-/_}
  hy_next=$(awk -F. -v OFS=. '{ $3 = $3 + 1; print }' <<<"$hy_pin")
  git reset -q --hard; current; released 3; echo "$hy_next" >> "$STUB/remote-$hy_repo"
  # REQ-001-D068
  expect 1 "an app with a hyphen in its repository's name is bumped" scripts/check-updates.sh --fail --write
  has "  under its app's name" "| $hy_app | $hy_pin | $hy_next | update (due) |"
  expect 0 "  the README row too (check-pins)" scripts/check-pins.sh
else
  ok "no app with a hyphen in its repository's name in apps.json: bump case skipped"
fi
git reset -q --hard; current; released 3
# REQ-001-D069
expect 0 "nothing due writes nothing" scripts/check-updates.sh --fail --write
git diff --quiet && ok "  no change" || bad "  changed: $(git diff --stat)"

# --- updates.yml: REQ-001-PRS-F006, REQ-001-PRS-F014 ---------------------
echo "== updates.yml, the issue and the pull request (REQ-001-PRS-F006, REQ-001-PRS-F014)"
step_of updates.yml "Check for newer releases" > "$work/check"
step_of updates.yml "Pull request" > "$work/pr"
[[ -s "$work/check" && -s "$work/pr" ]] || bad "updates.yml has no step \"Check for newer releases\" or \"Pull request\""
runs() { # <exit code> <description> <step>: the step as the workflow runs it
  rm -f "$STUB"/{gh-calls,git-pushes}
  expect "$1" "$2" env TITLE="Upstream updates available" BRANCH=update/pins GH_TOKEN=t GITHUB_OUTPUT="$work/outputs" \
    GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=own/repo bash -e "$work/$3"
}
called() { # <description> <text>: gh was called with it
  grep -qF -- "$2" "$STUB/gh-calls" 2>/dev/null && ok "  $1" || bad "  $1; gh got: $(cat "$STUB/gh-calls" 2>/dev/null)"
}
fresh
git update-ref refs/remotes/origin/main HEAD
rm -f "$STUB"/{issue,pr,no-pr}
current; released 3; echo "$newer" >> "$STUB/remote-erpnext"
# REQ-001-D057
runs 0 "a newer release, no issue open" check
called "opens one" "issue create --title Upstream updates available"
echo 7 > "$STUB/issue"
# REQ-001-D058
runs 0 "a newer release, an issue open" check
called "updates it" "issue edit 7"
grep -q create "$STUB/gh-calls" && bad "  opens a second one" || ok "  opens no second one"
current
# REQ-001-D059
runs 0 "everything current, an issue open" check
called "closes it" "issue close 7"
echo "$pin_major.99.0" >> "$STUB/remote-$app"
: > "$work/outputs"
# REQ-001-D060
runs 0 "an app is due" check
grep -qx rc=1 "$work/outputs" && ok "  the run fails at its end (rc=1)" || bad "  outputs: $(cat "$work/outputs")"
cp apps.json README.md report.md "$work/"
again() { # the checkout as the check left it, on main
  git checkout -q -f main && cp "$work/apps.json" "$work/README.md" "$work/report.md" .
}
# REQ-001-D070
runs 0 "the bump, no pull request open" pr
called "opens one" "pr create --base main --head update/pins"
called "starts Build on it" "workflow run build.yml --ref update/pins"
grep -q "HEAD:refs/heads/update/pins" "$STUB/git-pushes" && ok "  pushes the branch" || bad "  no push"
[[ "$(git diff --name-only main update/pins | tr '\n' ' ')" == "README.md apps.json " ]] && ok "  with the bump alone" || bad "  changes: $(git diff --name-only main update/pins)"
git update-ref refs/remotes/origin/update/pins update/pins; echo 8 > "$STUB/pr"
# REQ-001-D071
again; runs 0 "the bump, its pull request open" pr
called "refreshes it" "pr edit 8"
grep -q "pr create" "$STUB/gh-calls" && bad "  opens a second one" || ok "  opens no second one"
grep -q "HEAD:refs/heads/update/pins" "$STUB/git-pushes" 2>/dev/null && ok "  pushes the branch" || bad "  no push"
rm -f "$STUB/pr"; touch "$STUB/no-pr"
# REQ-001-D073
again; runs 0 "a pull request that may not be opened" pr
grep -qF "https://github.com/own/repo/compare/main...update/pins" "$STUB/issue-body" && ok "  the issue links it" || bad "  the issue: $(cat "$STUB/issue-body")"
rm -f "$STUB/no-pr"
git checkout -q -f update/pins; echo x > a-fix; commit "a maintainer's fix"
git update-ref refs/remotes/origin/update/pins HEAD
# REQ-001-D074
again; runs 0 "a commit by others on the branch" pr
[[ ! -f "$STUB/git-pushes" && ! -f "$STUB/gh-calls" ]] && ok "  isn't overwritten" || bad "  pushed: $(cat "$STUB/git-pushes" "$STUB/gh-calls" 2>/dev/null)"
rm -f "$STUB/issue"

echo
if (( failed )); then echo "$failed check(s) failed"; exit 1; fi
echo "all checks passed"

#!/bin/bash
# shellcheck disable=SC2016,SC2015  # sed expressions and Markdown in single
# quotes; `ok` always succeeds, so `test && ok || bad` is an if-else.
# Tests of the scripts that decide what is built, published, released and
# deleted, without network or registry: each case runs a script in a scratch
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
# docker: $STUB/docker holds "exists", "missing" (docker manifest inspect) or
# an error; every call is logged to $STUB/docker-calls.
cat > "$work/bin/docker" <<'EOF'
#!/bin/bash
echo "$*" >> "$STUB/docker-calls"
case "$(cat "$STUB/docker" 2>/dev/null)" in
  exists) exit 0 ;;
  missing) echo "manifest unknown" >&2; exit 1 ;;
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
  *hub.docker.com*/tags\?*) jq -nc '{results: [{name: "v16.65.0"}], next: null}' ;;
  *) echo "curl stub: no answer for $url" >&2; exit 22 ;;
esac
EOF
# gh api for the packages API; deletions are logged to $STUB/deleted. For the
# releases: $STUB/released exists if the tag has one, $STUB/unattested holds
# the predicate type that doesn't verify, calls that create go to $STUB/created.
cat > "$work/bin/gh" <<'EOF'
#!/bin/bash
[[ -f "$STUB/gh-fail" ]] && { echo "gh: HTTP 502" >&2; exit 1; }
case "$1 $2" in
  "release view") [[ -f "$STUB/released" ]] && exit 0; echo "release not found" >&2; exit 1 ;;
  "release create") printf '%s\n' "$*" > "$STUB/created"; exit 0 ;;
  "attestation verify") [[ ! -f "$STUB/unattested" || "$*" != *"$(cat "$STUB/unattested")"* ]]; exit ;;
esac
if [[ "$*" == *"-X DELETE"* ]]; then echo "${*: -1}" >> "$STUB/deleted"; exit 0; fi
cat "$STUB/versions"
EOF
# git ls-remote answers from $STUB/remote-<repo name>; a fetch from GitHub and
# the date of what it fetched from $STUB/released-at (none: the fetch fails);
# the rest is git.
cat > "$work/bin/git" <<EOF
#!/bin/bash
if [[ "\$1" == ls-remote ]]; then
  [[ -f "\$STUB/remote-fail" ]] && exit 128
  url=\${*: -2:1}; name=\${url%/}; name=\${name%.git}; name=\${name##*/}
  sed 's|^|0000000000000000000000000000000000000000\trefs/tags/|' "\$STUB/remote-\$name" 2>/dev/null
  exit 0
fi
case "\$*" in
  *" fetch "*https://*) [[ -f "\$STUB/released-at" ]]; exit ;;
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
tag_moves yes "an app pin" apps.json "s/\"$pin_re\"/\"$pin_next\"/"
tag_moves yes "a build.env setting" build.env 's/^BENCH_BUILD=.*/BENCH_BUILD=9/'
tag_moves yes "a Containerfile line" Containerfile 's/^USER frappe$/USER  frappe/'
tag_moves yes "a Containerfile parser directive" Containerfile '1s/dockerfile:1/dockerfile:1.12/'
tag_moves yes "a scripts/build.sh line" scripts/build.sh 's/--platform linux\/amd64/--platform linux\/arm64/'
tag_moves yes "a file in resources/" resources/start.sh '$a# x'
tag_moves yes "a notice the image carries" LICENSES/saxonche/saxon/JLINE2.txt '$a x'
tag_moves no "another licence file" LICENSES/frappe_docker-MIT.txt '$a x'
tag_moves no "a Containerfile comment" Containerfile '5s/$/ x/'
tag_moves no "a scripts/build.sh comment" scripts/build.sh '2s/$/ x/'
tag_moves no "a build.env comment" build.env '1s/$/ x/'
tag_moves no "the README" README.md '1s/$/ x/'
tag_moves no "a workflow" .github/workflows/build.yml '1s/$/ x/'
tag_moves no "a check" scripts/check-pins.sh '2s/$/ x/'
[[ "$base" =~ ^16\.[0-9]+\.[0-9]+-[0-9a-f]{16}$ ]] && ok "tag is <ERPNext version>-<16 hex>: $base" || bad "tag format: $base"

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
expect 0 "the checkout passes" scripts/check-pins.sh
pins 1 "an app on a branch" apps.json "0,/\"$pin_re\"/s//\"main\"/" "pinned to 'main'"
pins 1 "a short commit pin" apps.json "0,/\"$pin_re\"/s//\"abc1234\"/" "abc1234"
pins 1 "ERPNext on a commit" apps.json '0,/"v16\.[0-9]*\.[0-9]*"/s//"0123456789012345678901234567890123456789"/' "erpnext must be pinned"
pins 1 "ERPNext not first" apps.json '0,/frappe\/erpnext/s//frappe\/erpnext_x/' "first apps.json entry"
pins 1 "an app twice, differing in case" apps.json "s|\"$app_url\"|\"${app_url^^}\"},{\"url\": \"$app_url\", \"branch\": \"$pin\"|" "more than once"
pins 1 "Frappe not an exact tag" build.env 's/^FRAPPE_BRANCH=.*/FRAPPE_BRANCH=version-16/' "FRAPPE_BRANCH"
pins 1 "a base image without a digest" build.env 's/^BASE_DIGEST=.*/BASE_DIGEST=v16/' "BASE_DIGEST"
pins 1 "Frappe and ERPNext of different majors" build.env 's/^FRAPPE_BRANCH=.*/FRAPPE_BRANCH=v15.90.0/' "different major"
pins 1 "an app of another major than Frappe" apps.json "s/\"$pin_re\"/\"v1.0.0\"/" "$app v1.0.0 is not of Frappe's major"
pins 1 "a README version that differs" README.md "/\\[$app\\]/s/| \`$pin_re\` |/| \`${pin}x\` |/" "lacks $app"
pins 1 "an app missing from the README" README.md '/\[simple_subscription\]/d' "simple_subscription"
jq '. + [{"url": "https://github.com/alyf-de/erpnext_pdf-on-submit", "branch": "0123456789abcdef0123456789abcdef01234567"}]' apps.json > "$work/a" && cp "$work/a" apps.json
edit README.md '/\[simple_subscription\]/a | [erpnext_pdf_on_submit](https://github.com/alyf-de/erpnext_pdf-on-submit) | `0123456789abcdef0123456789abcdef01234567` | GPL-3.0 | PDF |'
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
expect 2 "a failing lookup fails closed" "$root/scripts/tag-status.sh" x:1
grep -qx missing <<<"$out" && bad "  reported missing" || ok "  never reports missing"

# --- tests-changed.sh ---------------------------------------------------
echo "== tests-changed.sh"
fresh
git branch -q base
changed() { # <exit code> <description> <file> <sed expression>
  git checkout -q -B pr base && edit "$3" "$4" && commit "$2"
  expect "$1" "$2" scripts/tests-changed.sh base
}
changed 1 "a README change isn't a test change" README.md '1s/$/ x/'
changed 0 "the smoke test" scripts/smoke-test-image.py '1s/$/ x/'
changed 0 "the site test's stack" scripts/site-test.compose.yaml '1s/$/ x/'
changed 0 "the site test's MariaDB" tools/Dockerfile 's/^FROM mariadb:11\.8@sha256:[0-9a-f]*/FROM mariadb:11.8@sha256:0000000000000000000000000000000000000000000000000000000000000000/'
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
echo error > "$STUB/docker"
expect 1 "a failing linter fails the run" scripts/lint.sh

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
has "  counts the packages, and those a rebuild can update" "Packages: 5. A rebuild can update 2 of them"
has "  a Debian package" "| openssl | 3.0 | Debian | 0 | 1 |"
has "  a Python package" "| setuptools | 70.3.0 | Python | 0 | 1 |"
has "  an app's Node package, its copies in one row" "| ws | 8.11.0 | app frappe | 0 | 2 |"
has "  npm's own" "| tar | 7.5.22 | frappe/base (Node.js) | 0 | 1 |"
has "  a Go binary by its file" "| esbuild (stdlib) | v1.19 | app frappe | 1 | 0 |"
lacks "  nothing without a fix" zlib
lacks "  nothing below high" bash
[[ $(grep -m1 -A1 '^|:--' <<<"$out" | tail -1) == "| esbuild"* ]] && ok "  the critical one first" || bad "  order: $out"
echo '{"Results": [{"Class": "os-pkgs", "Type": "debian", "Target": "x"}]}' > "$work/trivy.json"
expect 0 "a report without findings" "$root/scripts/fixable.sh" "$work/trivy.json"
has "  says none" "None."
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
has "  the image with its digest" "erpnext-zoo:$new@sha256:$new"
has "  the previous release" "### Versions since $old"
has "  the changed app pin" "| $app | \`$pin\` | \`$pin_next\` |"
has "  the changed BENCH_BUILD" '| BENCH_BUILD | `1` | `2` |'
has "  a base image pushed again under its tag" "@$(printf %012d 0)\` |"
lacks "  no unchanged base image" "| frappe/build |"
has "  an added app by its app's name (\"-\" as \"_\")" '| an_added_app | – | `v0.1.0` |'
lacks "  no unchanged pin" "| erpnext |"
has "  the attestation check" "--repo Interlusion/erpnext-zoo --source-ref refs/heads/main"
lacks "  no app is called new or removed but the added one" "is removed**"
has "  says an added app needs install-app" '**an_added_app is new**'
has "  links the steps for a site" "building-on-the-image.md#6-move-to-a-new-tag"
anchor=$(sed -n 's/^## \(6\. Move to a new tag\)$/\1/p' docs/guides/building-on-the-image.md)
[[ -n "$anchor" ]] && ok "  the guide has that section" || bad "  the guide has no section \"6. Move to a new tag\""
expect 2 "a mistyped --dry-run" scripts/release.sh "$new" --dryrun
rm -f "$STUB"/{released,unattested,created}
expect 0 "a tag with both attestations" scripts/release.sh "$new"
grep -qF -- "release create $new " "$STUB/created" 2>/dev/null && grep -qF -- "--latest=true" "$STUB/created" &&
  ok "  is released, as the latest" || bad "  gh got: $(cat "$STUB/created" 2>/dev/null)"
for type in slsa.dev/provenance cyclonedx.org/bom; do
  rm -f "$STUB/created"; echo "$type" > "$STUB/unattested"
  expect 1 "a tag without a verifiable $type attestation" scripts/release.sh "$new"
  [[ ! -f "$STUB/created" ]] && ok "  gets no release" || bad "  gh got: $(cat "$STUB/created")"
done
rm -f "$STUB/unattested"; touch "$STUB/released"
expect 0 "a tag that has a release" scripts/release.sh "$new"
[[ ! -f "$STUB/created" ]] && ok "  is left alone" || bad "  gh got: $(cat "$STUB/created")"
rm -f "$STUB/released"
jq 'map(select(.url | endswith("an-added-app.git") | not))' apps.json > "$work/a" && cp "$work/a" apps.json
git tag "$new"; commit "drop an app"
third=$(scripts/bench-hash.sh --tag); git rev-parse HEAD > "$STUB/rev-$third"
expect 0 "notes for a tag that drops an app" scripts/release.sh "$third" --dry-run
has "  say to uninstall it first" '**an_added_app is removed**'
echo "0000000000000000000000000000000000000000" > "$STUB/rev-$new"
expect 1 "an image built from a commit outside the history" scripts/release.sh "$new" --dry-run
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
expect 0 "the first parent's tag, published" scripts/prev-tag.sh "pr-$third"
prev_is "is it, not the last by version" "$second"
printf '%s\n' "$first" "$decoy" > "$STUB/tags"
expect 0 "the first parent's tag unpublished" scripts/prev-tag.sh "$third"
prev_is "the published one before it" "$first"
printf '%s\n' "$first" "$second" "$third" "$decoy" > "$STUB/tags"
edit README.md '1s/$/ x/'
commit "same inputs"
expect 0 "a change that keeps the tag" scripts/prev-tag.sh "$third"
prev_is "the tag before it, not itself" "$second"
git clone -q --depth 2 "file://$PWD" "$work/shallow"
expect 2 "a shallow clone without a published tag fails" "$work/shallow/scripts/prev-tag.sh" "$third"
rm -rf "$work/shallow"
printf '%s\n' "$third" "$decoy" > "$STUB/tags"
expect 0 "no published tag in the history" scripts/prev-tag.sh "$third"
prev_is "prints nothing" ""
printf '%s\n' "$third" "pr-$third" > "$STUB/tags"
expect 0 "no other main tag" scripts/prev-tag.sh "$third"
prev_is "prints nothing" ""
touch "$STUB/curl-fail"
expect 2 "a failed registry lookup fails" scripts/prev-tag.sh "$third"
rm -f "$STUB/curl-fail"

# --- delete-pr-images.sh: REQ-001-PRS-F011 ------------------------------
echo "== delete-pr-images.sh (REQ-001-PRS-F011)"
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
cat > "$STUB/versions" <<EOF
[{"id": 1, "name": "sha256:01", "updated_at": "2020-01-01T00:00:00Z", "metadata": {"container": {"tags": ["pr-16.0.0-a"]}}},
 {"id": 2, "name": "sha256:02", "updated_at": "2020-01-01T00:00:00Z", "metadata": {"container": {"tags": ["sha256-01"]}}},
 {"id": 3, "name": "sha256:03", "updated_at": "2020-01-01T00:00:00Z", "metadata": {"container": {"tags": []}}},
 {"id": 4, "name": "sha256:04", "updated_at": "2020-01-01T00:00:00Z", "metadata": {"container": {"tags": []}}},
 {"id": 5, "name": "sha256:05", "updated_at": "$now", "metadata": {"container": {"tags": ["pr-16.0.0-b"]}}},
 {"id": 6, "name": "sha256:06", "updated_at": "2020-01-01T00:00:00Z", "metadata": {"container": {"tags": ["16.0.0-c"]}}},
 {"id": 7, "name": "sha256:07", "updated_at": "2020-01-01T00:00:00Z", "metadata": {"container": {"tags": ["sha256-06"]}}},
 {"id": 8, "name": "sha256:08", "updated_at": "2020-01-01T00:00:00Z", "metadata": {"container": {"tags": ["pr-16.0.0-c", "16.0.0-d"]}}}]
EOF
echo '{"manifests": [{"digest": "sha256:03"}, {"digest": "sha256:04"}]}' > "$STUB/index-sha256:02"
echo '{"manifests": [{"digest": "sha256:04"}]}' > "$STUB/index-sha256:07"
rm -f "$STUB/deleted"
expect 0 "deletes old pr- images" "$root/scripts/delete-pr-images.sh"
deleted=$(sort -n "$STUB/deleted" 2>/dev/null | sed 's|.*/||' | tr '\n' ' ')
[[ "$deleted" == "1 2 3 " ]] && ok "  the image, its referrers index and its attestation (ids 1 2 3)" ||
  bad "  deleted ids: ${deleted:-none}, wanted 1 2 3"
has "  warns about a pr- tag next to a main tag" "Skipping sha256:08"
rm -f "$STUB/deleted"
touch "$STUB/gh-fail"
expect fail "a failed lookup stops the run" "$root/scripts/delete-pr-images.sh"
[[ ! -f "$STUB/deleted" ]] && ok "  nothing deleted" || bad "  deleted: $(cat "$STUB/deleted")"
rm -f "$STUB/gh-fail"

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
echo "$pin_major.99.0" >> "$STUB/remote-$app"
expect 1 "an app with a newer release is due" scripts/check-updates.sh --fail
has "  marks it due" "| $app | $pin | $pin_major.99.0 | update (due) |"
current; echo "$newer" >> "$STUB/remote-erpnext"; released 3
expect 0 "a newer ERPNext with a young pin is listed, not due" scripts/check-updates.sh --fail
has "  lists it" "update (pin is 3 days old)"
released 45
expect 1 "a newer ERPNext with a pin older than 30 days is due" scripts/check-updates.sh --fail
rm -f "$STUB/released-at"
expect 2 "a failed lookup of the pin's age fails" scripts/check-updates.sh --fail
has "  isn't called due" "update (pin age: lookup failed)"
released 45
touch "$STUB/remote-fail"
expect 2 "a failed lookup fails" scripts/check-updates.sh --fail
rm -f "$STUB/remote-fail"
current; released 3
base_tag=$(sed -n 's/^BASE_TAG=//p' build.env)
echo "sha256:$(printf %064d 1)" > "$STUB/hub-base-$base_tag"
expect 1 "a re-pushed frappe/base is due" scripts/check-updates.sh --fail
has "  says so" "| update (due: re-pushed) |"

echo "== check-updates.sh --write"
git reset -q --hard
current; echo "$newer" >> "$STUB/remote-erpnext"; echo "$pin_major.99.0" >> "$STUB/remote-$app"; released 45
echo v16.70.0 > "$STUB/frappe-of-erpnext"
expect 1 "due bumps are written" scripts/check-updates.sh --fail --write
has "  says what it bumped" "- erpnext $erpnext → $newer"
[[ $(jq -r '.[0].branch' apps.json) == "$newer" ]] && ok "  apps.json: erpnext $newer" || bad "  apps.json erpnext: $(jq -r '.[0].branch' apps.json)"
[[ $(jq -r --arg u "$app_url" '.[] | select(.url == $u) | .branch' apps.json) == "$pin_major.99.0" ]] && ok "  apps.json: $app $pin_major.99.0" || bad "  apps.json $app"
grep -qx 'FRAPPE_BRANCH=v16.70.0' build.env && grep -qx 'BASE_TAG=v16.70.0' build.env && grep -qx 'BUILD_TAG=v16.70.0' build.env &&
  grep -qx 'BENCH_BUILD=1' build.env && ok "  build.env: Frappe from the provenance, base images, BENCH_BUILD 1" || bad "  build.env: $(grep -E '^(FRAPPE|BASE|BUILD|BENCH)' build.env | tr '\n' ' ')"
old_digest=$(git show HEAD:build.env | sed -n 's/^BASE_DIGEST=//p')
grep -qF "$old_digest" build.env && bad "  build.env: digests unchanged" || ok "  build.env: new digests (scripts/pin-bases.sh)"
expect 0 "the result passes check-pins (README included)" scripts/check-pins.sh
git reset -q --hard; rm -f "$STUB/frappe-of-erpnext"
expect 1 "ERPNext without a known Frappe pair" scripts/check-updates.sh --fail --write
has "  stays and says why" "erpnext stays at $erpnext"
[[ $(jq -r '.[0].branch' apps.json) == "$erpnext" ]] && ok "  apps.json: erpnext unchanged" || bad "  apps.json erpnext changed"
expect 0 "  the other bumps still pass check-pins" scripts/check-pins.sh
git reset -q --hard; current; released 3
echo "sha256:$(printf %064d 1)" > "$STUB/hub-base-$base_tag"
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
  expect 1 "an app with a hyphen in its repository's name is bumped" scripts/check-updates.sh --fail --write
  has "  under its app's name" "| $hy_app | $hy_pin | $hy_next | update (due) |"
  expect 0 "  the README row too (check-pins)" scripts/check-pins.sh
else
  ok "no app with a hyphen in its repository's name in apps.json: bump case skipped"
fi
git reset -q --hard; current; released 3
expect 0 "nothing due writes nothing" scripts/check-updates.sh --fail --write
git diff --quiet && ok "  no change" || bad "  changed: $(git diff --stat)"

echo
if (( failed )); then echo "$failed check(s) failed"; exit 1; fi
echo "all checks passed"

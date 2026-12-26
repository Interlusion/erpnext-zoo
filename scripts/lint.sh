#!/bin/bash
# The linters, each in its pinned container (tools/Dockerfile), read-only on
# the checkout: actionlint and zizmor (workflows), shellcheck (scripts),
# hadolint (Containerfile, .hadolint.yaml), ruff (Python, ruff.toml), a
# Python 3.14 syntax check, the Markdown links (scripts/check-links.sh), the
# specs' IDs and case keys (scripts/check-specs.sh) and gitleaks over the git history (all of it in a full clone). Runs every one
# and fails if any failed. Run by CI's check job and `make lint`.
# zizmor runs offline, unless ZIZMOR_GITHUB_TOKEN holds a token, as in CI: it
# then also asks GitHub whether each pinned action's commit is in its
# repository and the version named, and whether it has known vulnerabilities.
set -uo pipefail
cd -P "$(dirname "$0")/.." || exit 1

fail=0
opts=() # more `docker run` options for the next tool
run() { # tool args...: the tool's image with the checkout at /w
  local tool=$1 image
  shift
  image=$(scripts/tool.sh "$tool") || { fail=1; return; }
  echo "== $tool"
  docker run --rm "${opts[@]}" -v "$PWD":/w:ro -w /w "$image" "$@" || { echo "::error::$tool failed"; fail=1; }
}

run actionlint -color
if [[ -n "${ZIZMOR_GITHUB_TOKEN:-}" ]]; then
  opts=(-e ZIZMOR_GITHUB_TOKEN)
  run zizmor --no-progress .
  opts=()
else
  run zizmor --offline --no-progress .
fi
run shellcheck scripts/*.sh resources/*.sh tests/*.sh
run hadolint hadolint Containerfile
run ruff check --no-cache .
run python scripts/compile-py.sh
echo "== executable scripts"
# What CI runs directly must be executable in git, not only in a checkout.
modes=$(git ls-files -s -- 'scripts/*.sh' 'tests/*.sh' | awk '$1 != "100755" { print $4 }')
[[ -z "$modes" ]] || { echo "::error::not executable in git (git update-index --chmod=+x): $modes"; fail=1; }
echo "== links"
scripts/check-links.sh || { echo "::error::links failed"; fail=1; }
echo "== specs"
scripts/check-specs.sh || { echo "::error::specs failed"; fail=1; }
# The checkout and its Git directory at their own paths: in a worktree or a
# submodule, .git is a file that names a directory outside the checkout.
# gitleaks passes where Git can't read the commits; Git, asked too, fails.
history=$(git rev-parse --path-format=absolute --git-common-dir)
opts=(-v "$PWD":"$PWD":ro -v "$history":"$history":ro)
run gitleaks git --no-banner --redact "$PWD"
opts+=(--entrypoint git)
run gitleaks -C "$PWD" rev-list --quiet HEAD
exit $fail

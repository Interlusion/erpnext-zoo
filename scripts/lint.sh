#!/bin/bash
# The linters, each in its pinned container (tools/Dockerfile), read-only on
# the checkout: actionlint and zizmor (workflows; zizmor offline, no GitHub
# API), shellcheck (scripts), hadolint (Containerfile, .hadolint.yaml), a
# Python 3.14 syntax check, the Markdown links (scripts/check-links.sh) and
# gitleaks over the git history (all of it in a full clone). Runs every one
# and fails if any failed. Run by CI's check job and `make lint`.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

fail=0
run() { # tool args...: the tool's image with the checkout at /w
  local tool=$1 image
  shift
  image=$(scripts/tool.sh "$tool") || { fail=1; return; }
  echo "== $tool"
  docker run --rm -v "$PWD":/w:ro -w /w "$image" "$@" || { echo "::error::$tool failed"; fail=1; }
}

run actionlint -color
run zizmor --offline --no-progress .
run shellcheck scripts/*.sh resources/*.sh tests/*.sh
run hadolint hadolint Containerfile
run python scripts/compile-py.sh
echo "== executable scripts"
# What CI runs directly must be executable in git, not only in a checkout.
modes=$(git ls-files -s -- 'scripts/*.sh' 'tests/*.sh' | awk '$1 != "100755" { print $4 }')
[[ -z "$modes" ]] || { echo "::error::not executable in git (git update-index --chmod=+x): $modes"; fail=1; }
echo "== links"
scripts/check-links.sh || { echo "::error::links failed"; fail=1; }
run gitleaks git --no-banner --redact /w
exit $fail

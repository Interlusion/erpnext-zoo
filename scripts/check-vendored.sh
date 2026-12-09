#!/bin/bash
# The files of resources/ are frappe_docker's resources/core/ files of the
# release the Containerfile header names, byte for byte (AGENTS.md: vendored
# unchanged). Fetches them from raw.githubusercontent.com (no GitHub API).
# Run by CI's check job and `make check`.
set -euo pipefail
cd "$(dirname "$0")/.."

release=$(sed -n 's/^# Based on frappe_docker \(v[^ ]*\) .*/\1/p' Containerfile)
[[ -n "$release" ]] || { echo "::error::no frappe_docker release in the Containerfile header"; exit 1; }
fail=0
for file in resources/*; do
  url="https://raw.githubusercontent.com/frappe/frappe_docker/${release//+/%2B}/resources/core/${file#resources/}"
  if ! upstream=$(curl -fsS --retry 3 --max-time 30 "$url" | sha256sum | cut -d' ' -f1) ||
    [[ "$upstream" == "$(printf '' | sha256sum | cut -d' ' -f1)" ]]; then
    echo "::error::$file: can't fetch $url"
    fail=1
  elif [[ "$upstream" != "$(sha256sum < "$file" | cut -d' ' -f1)" ]]; then
    echo "::error::$file differs from frappe_docker $release; re-vendor it, don't edit it"
    fail=1
  fi
done
[[ $fail -eq 0 ]] && echo "resources/ is frappe_docker $release's resources/core/."
exit $fail

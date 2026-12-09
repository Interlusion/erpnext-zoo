#!/bin/bash
# Prints "exists" or "missing" for an image reference. Fails closed: any other
# registry answer (auth, rate limit, network) exits 2, so a lookup error is
# never mistaken for a missing tag (which would rebuild and overwrite it).
# Needs `docker login` for private images. Usage: scripts/tag-status.sh <ref>
set -uo pipefail

ref=${1:?usage: $0 <image ref>}
for attempt in 1 2 3; do
  if out=$(docker manifest inspect "$ref" 2>&1 >/dev/null); then
    echo exists
    exit 0
  fi
  if grep -qiE 'manifest unknown|no such manifest' <<<"$out"; then
    echo missing
    exit 0
  fi
  echo "tag-status: attempt $attempt for $ref failed: $out" >&2
  sleep $((attempt * 5))
done
echo "::error::Cannot tell whether $ref exists (see above). Not treating it as missing." >&2
exit 2

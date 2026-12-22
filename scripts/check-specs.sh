#!/bin/bash
# The specs' IDs and case keys (docs/specs/README.md, "IDs"): each case of a
# Definition of Done has a key of its own below the header's `Next case key`,
# and is cited by a test or marked "(inspection)"; every requirement and case
# the repository cites exists, by its name and never as a range; a spec names
# no test. A test cites a case in a comment, as `# REQ-NNN-DNNN`, in tests/,
# scripts/ or .github/workflows/. Run by scripts/lint.sh.
set -euo pipefail
cd "$(dirname "$0")/.."

fail=0
err() { echo "::error::$*"; fail=1; }
id='REQ-[0-9]{3}-((URS|PRS)-N?F[0-9]{3}|P[0-9]+(-[0-9]+)?|D[0-9]{3,})'
defined="" # every ID the specs define, in full

for spec in docs/specs/req-*.md; do
  n=$(basename "$spec" | grep -oE '^req-[0-9]{3}' | tr '[:lower:]' '[:upper:]')
  next=$(sed -n 's/^| \*\*Next case key\*\* | D\([0-9]*\) |$/\1/p' "$spec")
  [[ -n "$next" ]] || { err "$spec: no 'Next case key' in the header"; continue; }
  # The bullets of the Definitions of Done, without their Verification line.
  cases=$(awk '/^\*\*Definition of Done\*\*/ { on = 1; next } /^(#|\*\*)/ { on = 0 }
    on && /^- / && !/^- Verification: / { print substr($0, 3) }' "$spec")
  bare=$(grep -vE '^D[0-9]{3,} ' <<<"$cases" || true)
  [[ -z "$bare" ]] || err "$spec: cases without a key: $bare"
  keys=$(grep -oE '^D[0-9]{3,}' <<<"$cases" || true)
  twice=$(sort <<<"$keys" | uniq -d)
  [[ -z "$twice" ]] || err "$spec: given twice: $twice"
  for key in $keys; do
    (( 10#${key#D} < 10#$next )) || err "$spec: $key isn't below Next case key D$next"
  done
  while read -r key; do
    grep -rqE --exclude-dir=__pycache__ --exclude=check-specs.sh "$n-$key([^0-9]|\$)" tests scripts .github/workflows ||
      err "$spec: no test cites $n-$key"
  done < <(grep -v '(inspection)$' <<<"$cases" | grep -oE '^D[0-9]{3,}' || true)
  if grep -nE '(^|[^a-z])tests/|(smoke|site)-test' "$spec"; then err "$spec names a test (above); the test cites the case"; fi
  defined+=$(grep -oE "^(#+|-) $id" "$spec" | grep -oE 'REQ.*' || true)$'\n'
  for key in $keys; do defined+=$n-$key$'\n'; done
done

files=$(git ls-files --cached --others --exclude-standard -- ':!LICENSES' ':!resources')
# shellcheck disable=SC2086  # no name in this repository has a space
cited=$(grep -hoE "(^|[^A-Z-])$id" $files | grep -oE 'REQ.*' | sort -u)
unknown=$(comm -23 <(echo "$cited") <(sort -u <<<"$defined"))
[[ -z "$unknown" ]] || err "cited, but in no spec: $unknown"
# shellcheck disable=SC2086
if grep -nE "$id\`? ?(–|-|to|through|bis|\.\.\.?|…) ?\`?(REQ-|URS-|PRS-|N?F[0-9]|D[0-9])" $files; then
  err "IDs cited as a range (above); name each"
fi

(( fail )) || echo "Specs OK: $(grep -c . <<<"$defined") IDs, $(grep -cE -- '-D[0-9]+$' <<<"$defined") cases."
exit $fail

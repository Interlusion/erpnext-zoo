#!/bin/bash
# Links in the Markdown files: plain relative Markdown links only (no Obsidian
# wiki-links, which GitHub shows as text), and every local link and #anchor
# resolves (lychee, lychee.toml; offline). Run by CI and `make lint`.
set -euo pipefail
cd "$(dirname "$0")/.."

# [[target]] or [[target|text]]; `[[ -f x ]]` in a shell snippet has a space.
if grep -rnE --include='*.md' --exclude-dir=.git '\[\[[^] []' .; then
  echo "::error::Obsidian wiki-links above; use relative Markdown links: [text](path.md)"
  exit 1
fi
docker run --rm -v "$PWD":/w:ro -w /w lycheeverse/lychee:0.24.2 \
  --config lychee.toml --no-progress '**/*.md'

# Backlog

Open items that are not yet requirements. A larger item gets its own file (`item-NNN-*.md`) and leaves this list; done or rejected items go to `archive/`.

## Updates

- [ ] Re-vendor `resources/*.sh` when frappe_docker changes them.
  - `entrypoint.sh` (links the baked assets into `sites/` at container start) and `start.sh` (starts gunicorn) are vendored unchanged from the release named in the `Containerfile` header.
  - A new frappe_docker release shows up in the weekly "Upstream updates available" issue; then compare its `resources/core/` with ours and re-vendor if they changed ([README, "Updates"](../../README.md#updates), step 4). v4.4.0+f16 leaves both unchanged.
  - Low priority for images that set their own container commands.

## Registry

- [ ] Delete old `pr-` images.
  - Every pull request that changes an input publishes `pr-<tag>` (several GB) with its attestation tags (`sha256-<digest>`); nothing deletes them. Public packages cost nothing on GitHub, so this is tidiness, not cost.
  - Shape: a scheduled workflow (monthly is enough) deletes `pr-` tags older than 30 days with their attestation tags, never a main tag (images built on it pin those).
  - Not on pull-request close: a downstream pull request may still pin the `pr-` tag for a while after the merge here.
  - Open: which action or script; the packages API from inside Actions with `GITHUB_TOKEN` is fine.

# Backlog

Open items that are not yet requirements. A larger item gets its own file (`item-NNN-*.md`) and leaves this list. A done or rejected line is removed; a done or rejected item file moves to `archive/`.

## Updates

- [ ] Re-vendor `resources/*.sh` when frappe_docker changes them.
  - `entrypoint.sh` (links the baked assets into `sites/` at container start) and `start.sh` (starts gunicorn) are vendored unchanged from the release named in the `Containerfile` header.
  - A new frappe_docker release shows up in the weekly "Upstream updates available" issue; then compare its `resources/core/` with ours and re-vendor if they changed ([README, "Updates"](../../README.md#updates), step 4). v4.4.0+f16 leaves both unchanged.
  - Low priority for images that set their own container commands.

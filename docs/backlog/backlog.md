# Backlog

Open items that are not yet requirements. A larger item gets its own file (`item-NNN-*.md`) and leaves this list. A done or rejected line is removed; a done or rejected item file moves to `archive/`.

- **Drop eu_einvoice from `left_behind` in `scripts/site-test.sh`** once the upgrade site test can't start from a tag with it: when the two newest ERPNext versions among the main tags have haflinger_saddle, or the tags with eu_einvoice are deleted. Until then a change of the tests alone falls back to such a tag (`scripts/prev-tag.sh`).

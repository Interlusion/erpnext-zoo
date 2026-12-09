# Documentation

Docs for the erpnext-zoo bench image: how to build on it, what it must do and why it is built this way. The [README](../README.md) is the overview: contents and versions, tags, verification, updates.

## Quick navigation

| I want to … | Read |
|:--|:--|
| Build my own image on it | [Building on the image](guides/building-on-the-image.md) |
| Update ERPNext or an app, rebuild for a security fix | [README, "Updates"](../README.md#updates) |
| Know what the image must do | [REQ-001](specs/req-001-bench-image.md) |
| Know why it is built this way | [ADRs](arc42/adr/README.md) |
| See what is planned | [Backlog](backlog/backlog.md) |

## Where facts live

One home per fact; elsewhere name it and link.

| Fact | Home |
|:--|:--|
| App versions | `apps.json`; Frappe, base images and `BENCH_BUILD`: `build.env`. The README's version table is the one copy, checked by `scripts/check-pins.sh` |
| Deviations from frappe_docker | The `Containerfile` header |
| What makes up a tag | `scripts/bench-hash.sh` |
| The update policy | `scripts/check-updates.sh` and the README, "Updates" |
| Requirements | [specs/](specs/README.md) |
| Decisions | [arc42/adr/](arc42/adr/README.md) |
| Open work | [backlog/](backlog/backlog.md) |

## Document status

| Document | Status |
|:--|:--|
| Guides | Active: updated with every change they describe |
| ADRs | Proposed until the maintainer accepts them and they are in effect, then Accepted; superseded by new ADRs rather than rewritten |
| Specs | Draft until the maintainer accepts them |
| Backlog | One line per open item; a larger item gets its own file, done or rejected items move to `backlog/archive/` |

Layout and lifecycle follow `loxy-skills:managing-docs`; links are relative Markdown links.

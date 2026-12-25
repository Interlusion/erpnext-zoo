# AGENTS.md

## Project

Builds `ghcr.io/interlusion/erpnext-zoo`, a public ERPNext bench image:
Frappe, ERPNext and the apps of `apps.json` on frappe_docker's `frappe/base`.
Interlusion's own ERPNext image is built on it elsewhere; that image decides
which apps are in `apps.json`. `README.md` explains tags, use and updates.

## Rules

- **Public repository**: nothing about the sites, companies, customers,
  master data or deployment of anyone using the image; no secrets, no
  internal hostnames.
- **Pin apps to release tags (`vX.Y.Z`) or full commit SHAs**, never branches.
  `scripts/check-pins.sh` enforces it.
- **The tag comes from the inputs** (`scripts/bench-hash.sh --tag`): there is
  no tag to bump. A published tag is never overwritten; same tag, same inputs.
  To rebuild unchanged pins, raise `BENCH_BUILD` in `build.env`.
- **Every deviation from frappe_docker's layered Containerfile** is listed in
  the `Containerfile` header (the one complete list), and checked by the smoke
  test where it can be.
- **README's version table** is the one copy of the pins outside `apps.json`
  and `build.env`; change it in the same commit (`scripts/check-pins.sh`
  checks it).
- **Base images** are pinned by digest: after changing `BASE_TAG` or
  `BUILD_TAG`, run `make pin-bases`.
- `resources/*.sh` are vendored unchanged from the frappe_docker release
  named in the `Containerfile` header (`scripts/check-vendored.sh` compares
  them). Don't edit them; re-vendor from a newer release.
- **Actions are pinned by commit SHA** with the version as a comment;
  Dependabot updates them.

## Commands

- `make help` lists the targets. `make check` runs CI's check job without
  the registry lookup; run it before every commit.
- `make build` / `make smoke-test` / `make site-test` build and test an image
  for the machine they run on; CI builds what is published, for amd64. An
  arm64 image is for tests only (ADR-007). `tests/scripts.sh` (in
  `make check`) tests the scripts with stubs; a change to a script's
  behaviour comes with a case there.

## Docs

- Index: `docs/README.md` (with "Where facts live" and the documents'
  status). ADRs in `docs/arc42/adr/`: the next number, the sections of
  ADR-001 (Context, Decision, Alternatives Considered, Consequences,
  Reconsideration Triggers, Compliance, References), a row in its README.
  Guides in `docs/guides/`. Specs in `docs/specs/`: URS (what is needed),
  PRS (what is built, each with a Definition of Done naming how it is
  verified), every SHALL verifiable. The `loxy-skills` plugin
  (`.claude/settings.json`) has skills for both (`managing-docs`,
  `specifying-requirements`); these rules hold without it.
- **One home per fact**: change it there; elsewhere name it and link.
- Docs an agent drafts say so (Author "loxy (drafted with Claude)"). New
  ADRs start as Proposed and become Accepted when the maintainer accepts them;
  specs stay Draft until accepted, then they are Baselined.
- Requirement IDs always carry the spec's ID (`REQ-001-PRS-F003`), also in
  code comments and commits; outside this repository with the project code
  `ZOO` (`ZOO-REQ-001-PRS-F003`). Each is named, never a range.
- A test names the Definition of Done cases it proves by their keys, in a
  comment above it (`# REQ-001-D001`), and the spec names no test
  ([specs index](docs/specs/README.md#ids)); `scripts/check-specs.sh` checks it.

## Conventions

- Conventional Commits: `feat`, `fix`, `docs`, `ci`, `chore`, `refactor`.
  Image changes are `feat(image): …` or `fix(image): …`, e.g.
  `feat(image): ERPNext v16.62.0`.
- Keep scripts and agents off `api.github.com` (60 requests/h unauthenticated):
  use `git ls-remote`, `raw.githubusercontent.com`, `releases.atom`. Only CI
  calls it, with the workflow's token.
- Linters (CI and `make lint`, `scripts/lint.sh`): actionlint and zizmor for
  workflows, shellcheck for scripts, ruff for Python, hadolint for the
  Containerfile, gitleaks for the history. Their images are pinned in
  `tools/Dockerfile`, the one place to name a tool image.
- Markdown links are relative, never wiki-links; `scripts/check-links.sh`
  checks them.

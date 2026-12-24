# Architecture overview (arc42, short)

| Meta | Value |
|:-----|:------|
| **Status** | Accepted |
| **Date** | 2026-12-10 |
| **Author** | loxy (drafted with Claude) |

How the pieces of this repository fit together. Only the arc42 sections without another home are here; each fact stays where it is enforced, and this page links to it.

| arc42 section | Home |
|:--|:--|
| 1 Goals, 10 Quality, 12 Glossary | [REQ-001](../specs/req-001-bench-image.md): user stories, non-functional requirements, Terms |
| 2 Constraints | [AGENTS.md](../../AGENTS.md#rules), [ADR-004](adr/ADR-004-for-our-own-use.md) |
| 3 Context | Below |
| 4 Solution strategy, 9 Decisions | The [ADRs](adr/README.md) |
| 5 Building blocks | Below |
| 6 Runtime | Below |
| 7 Deployment | None here: the image built on this one is deployed, not this one ([ADR-004](adr/ADR-004-for-our-own-use.md)); how to run it: [Building on the image](../guides/building-on-the-image.md#5-run-it) |
| 8 Cross-cutting concepts | Tags from the inputs ([ADR-001](adr/ADR-001-tags-from-the-inputs.md)), pinning ([AGENTS.md](../../AGENTS.md#rules)), scanning and attestation ([ADR-003](adr/ADR-003-scanned-attested-rebuilt-on-demand.md)) |
| 11 Risks and technical debt | Below |

## 3. Context

```mermaid
flowchart LR
  subgraph upstream["Upstream (read)"]
    apps["Frappe, ERPNext and app repositories<br/>release tags (git ls-remote)"]
    fd["frappe_docker<br/>recipe, resources/, releases"]
    hub["Docker Hub<br/>frappe/base, frappe/build,<br/>frappe/erpnext provenance"]
    deb["Debian archive<br/>pending updates"]
  end
  subgraph gh["GitHub"]
    repo["This repository<br/>inputs, scripts, workflows"]
    actions["Actions<br/>build.yml, updates.yml,<br/>scan.yml, cleanup.yml"]
    ghcr["ghcr.io/interlusion/erpnext-zoo<br/>image, attestations"]
    rel["Releases, issue, bump PR,<br/>code scanning"]
  end
  down["The image built on this one<br/>(elsewhere)"]
  maint["Maintainer"]

  apps --> actions
  fd --> actions
  hub --> actions
  deb --> actions
  repo --> actions
  actions --> ghcr
  actions --> rel
  ghcr --> down
  rel --> maint
  maint --> repo
```

- **Inputs** are pinned in the repository: the apps in `apps.json` (release tags or SHAs), Frappe and the base images in `build.env` (tag and digest), frappe_docker's recipe in the `Containerfile` header and `resources/`. Debian's updates, the apps' Python dependencies and Ghostscript are resolved at build time ([ADR-003](adr/ADR-003-scanned-attested-rebuilt-on-demand.md)).
- **Lookups without a token stay off `api.github.com`**: tags come from `git ls-remote`, digests from Docker Hub and ghcr.io anonymously; only the workflows' own token calls it (issue, pull request, release, packages, zizmor's check of the actions) ([AGENTS.md](../../AGENTS.md#conventions), `scripts/check-updates.sh`).
- **Outputs**: the image and its attestations on ghcr.io, a release per main tag, the update issue and bump pull request, scan results in code scanning.
- **Consumer**: Interlusion's own image, built elsewhere, pins a tag by digest ([Building on the image](../guides/building-on-the-image.md)).

## 5. Building blocks

```mermaid
flowchart LR
  subgraph inputs["Inputs"]
    aj["apps.json"]
    be["build.env"]
    cf["Containerfile"]
    rs["resources/*.sh<br/>(vendored)"]
  end
  subgraph scripts["scripts/"]
    hash["bench-hash.sh<br/>tag from the inputs"]
    build["build.sh"]
    checks["check-pins.sh<br/>check-vendored.sh<br/>check-links.sh, lint.sh"]
    tests["smoke-test.sh<br/>site-test.sh"]
    reg["tag-status.sh, main-tags.sh<br/>prev-tag.sh, tests-changed.sh"]
    pub["release.sh<br/>delete-pr-images.sh"]
    upd["check-updates.sh<br/>pin-bases.sh"]
  end
  tools["tools/Dockerfile<br/>pinned tool and test images"]
  st["tests/scripts.sh<br/>scripts tested with stubs"]

  aj & be & cf & rs --> hash
  hash --> build
  aj & be --> checks
  build --> tests
  tools --> checks & tests
  upd --> aj & be
  st -.-> scripts
```

| Block | Job | Home |
|:--|:--|:--|
| Inputs | What is built: apps, Frappe, base images, recipe | `apps.json`, `build.env`, `Containerfile` (header: every deviation from frappe_docker), `resources/` |
| The image | Two stages: `builder` on `frappe/build` runs `bench init` with the apps and builds the assets; `bench` on `frappe/base` takes the bench and adds Debian's updates, Ghostscript and frappe_docker's entrypoint | `Containerfile` |
| Tag | `<ERPNext version>-<hash of the inputs>`; never overwritten | `scripts/bench-hash.sh`, [ADR-001](adr/ADR-001-tags-from-the-inputs.md) |
| Static checks | Pins, vendored files, links, linters | `scripts/check-*.sh`, `scripts/lint.sh`, `tools/Dockerfile` |
| Image tests | Without a site (apps, versions, deviations); with a site (fresh and upgraded, printed, served through nginx, an e-invoice made and received) | `scripts/smoke-test.sh`, `scripts/site-test.sh`, [REQ-001](../specs/req-001-bench-image.md) PRS-F004 and PRS-F013 |
| Registry lookups | Is a tag published, which main tags exist, which one an upgrade starts from | `scripts/tag-status.sh`, `scripts/main-tags.sh`, `scripts/prev-tag.sh` |
| Publishing | Release notes from the inputs; deleting old `pr-` images | `scripts/release.sh`, `scripts/delete-pr-images.sh` |
| Updates | Newer upstream releases, the bump | `scripts/check-updates.sh`, `scripts/pin-bases.sh` |
| Script tests | Every script above that decides what is built, published or deleted, with stubbed network | `tests/scripts.sh` |
| Workflows | When which script runs | `.github/workflows/`, overview in [Maintaining the image](../guides/maintaining.md#1-ci) |

## 6. Runtime

### A merge to main

```mermaid
sequenceDiagram
  participant GH as GitHub (push to main)
  participant C as check job
  participant B as build job
  participant R as ghcr.io
  participant A as attest job
  participant L as release job
  GH->>C: run build.yml
  C->>C: check-pins, check-vendored, lint, tests/scripts.sh
  C->>R: tag-status.sh: is bench-hash.sh's tag published?
  alt tag missing
    C->>B: build=true
    B->>B: build.sh, smoke test (and that it fails a broken image)
    B->>R: pull the previous main tag (prev-tag.sh)
    B->>B: site test, upgraded from it, then fresh
    B->>B: trivy scan and SBOM (reports, doesn't fail)
    B->>R: log in, push, digest
    B->>A: digest, SBOM
    A->>R: provenance and SBOM attestations, verified
  else tag published
    C->>L: nothing to build
  end
  L->>GH: release.sh: the release, unless the tag has one
```

A pull request from a branch of this repository runs the same, pushes and attests `pr-<tag>`, and gets no release; one from a fork builds and tests without pushing (`build.yml`, step "Tag status").

### The Monday update

```mermaid
sequenceDiagram
  participant U as updates.yml (Monday)
  participant S as check-updates.sh
  participant Up as Upstream
  participant I as Issue
  participant P as update/pins
  participant B as build.yml
  U->>S: --fail --write
  S->>Up: git ls-remote tags, Docker Hub digests, frappe/erpnext provenance
  S-->>U: report, with apps.json, build.env and README bumped
  U->>I: create, update or close "Upstream updates available"
  opt update due and a bump written
    U->>P: commit and force-push (only over its own commits)
    U->>B: start Build on the branch
    U->>P: open or refresh the pull request (or link it from the issue)
  end
  Note over U: the run fails when an update is due or a lookup failed
```

The policy (what is due) is in `scripts/check-updates.sh` and [Maintaining the image](../guides/maintaining.md#2-updates).

## 11. Risks and technical debt

| Risk | Effect | Mitigation today |
|:--|:--|:--|
| An app's release tag is moved upstream | A rebuild of the same pins (`BENCH_BUILD`) would take other code under a new tag; published tags are not affected | Pinning to full SHAs is allowed (`scripts/check-pins.sh`); the image's label `io.github.interlusion.erpnext-zoo.apps` names the apps' tags, not their commits |
| frappe_docker stops publishing `frappe/base` and `frappe/build` per Frappe release | No base image for a new Frappe | An assumption of [REQ-001](../specs/req-001-bench-image.md#assumptions); the update check reports a lookup failure |
| GitHub's free services for public repositories change (code scanning, attestations, runner minutes) | CI loses scanning or attestation | An assumption of [REQ-001](../specs/req-001-bench-image.md#assumptions) |
| Debian's updates, the apps' Python dependencies and Ghostscript are resolved at build time | Two builds of the same inputs can differ; the tag doesn't name them | Accepted in [ADR-003](adr/ADR-003-scanned-attested-rebuilt-on-demand.md); a tag is built once; the SBOM lists what is in it |
| The organisation doesn't let Actions open pull requests | The weekly bump has to be opened by hand | The issue links it (`updates.yml`) |
| The workflow's token can't create a git tag on an older commit whose workflows differ from main's | A release created late fails (HTTP 403) | Create that release with a maintainer's login (`scripts/release.sh <tag>`) |
| The frontends' `node_modules` and Frappe's esbuild are removed | An app with web assets can't be added in an image built on this one; Frappe Studio can't publish an app's bundle | The `Containerfile` header says how to keep Studio's packages; such an app goes into `apps.json` ([Building on the image](../guides/building-on-the-image.md#3-add-your-apps)) |
| saxonche (MPL-2.0, "Incompatible With Secondary Licenses") is conveyed beside the GPL apps | Publishing rests on a reading of the GPL no lawyer has confirmed | saxonche runs only in Haflinger's worker process; the image carries its notices; the smoke test checks both ([ADR-006](adr/ADR-006-saxonche-in-the-image.md)) |
| Published for linux/amd64 only | No arm64 hosts; an app that doesn't build for arm64 shows only at the next local build there | Decided in [ADR-004](adr/ADR-004-for-our-own-use.md); an arm64 machine builds its own image for tests ([ADR-007](adr/ADR-007-arm64-images-for-tests.md)) |
| A new frappe_docker release | Its recipe changes are taken over by hand | The update issue lists it; `scripts/check-vendored.sh` checks `resources/` against the named release |

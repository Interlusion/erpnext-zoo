# ADR-001: Tags from the inputs, published once

| Meta | Value |
|:-----|:------|
| **Status** | Accepted |
| **Date** | 2026-12-09 |
| **Author** | loxy (drafted with Claude) |

## Context

The image is the base of other images, which pin it by tag and digest. A tag has to stand for one set of inputs: the app pins, the Frappe and base image pins, the `Containerfile` and the vendored scripts. Rebuilding the same inputs gives different bytes (OS packages and transitive dependencies are resolved at build time), so a tag must never be built twice.

A tag with a build number that people raise (`16.60.0-3`) needs a check that every input change raises it, and still lets a forgotten bump fail late. An image built on this one also has to test a change to the bench before it is merged, which needs a published image from the pull request.

## Decision

1. **The tag is computed from the inputs**: `<ERPNext version>-<first 16 hex characters of the inputs' sha256>` (`scripts/bench-hash.sh --tag`). The same inputs give the same tag; any change to them gives a new one. There is no tag to raise.
2. **Published once, never overwritten.** CI builds a tag only when it isn't published, checks again right before the push, and stops when the registry can't be queried.
3. **Main publishes `<tag>`; a pull request from a branch of this repository publishes `pr-<tag>`**, for testing an image built on it. A pull request whose inputs main has already published builds nothing. Pull requests from forks and manual runs on other branches build and test without pushing.
4. **No moving tag** (`latest`, `16`, `16.60`).

## Alternatives Considered

### Alternative 1: A build number raised by hand

**Rejected because**: it needs a check that an input change raised it, and a forgotten bump fails only in CI; the hash can't be forgotten.

### Alternative 2: Commit SHA as the tag

**Rejected because**: a change to the docs or the checks would make a new tag for the same image, and the tag wouldn't show the ERPNext version.

### Alternative 3: Publish from main only

**Rejected because**: an image built on this one could test a bench change only after it is merged here.

## Consequences

### Positive

- A tag can't be reused for other inputs, and no bump can be forgotten.
- A pull request's image is tested downstream before the merge; main rebuilds it from the same inputs.
- Changes to docs and checks build nothing.

### Negative

- The tag says the ERPNext version, not the rest; the label `io.github.interlusion.erpnext-zoo.apps` and the README say the other versions.
- A bench change is built twice, on the pull request and on main.
- `pr-` tags stay in the package for 30 to about 60 days: a monthly job deletes those older than 30 days, never on pull-request close, since an image built on one may still pin it after the merge.

## Reconsideration Triggers

Revisit this decision when:

1. Users need to tell tags apart by more than the ERPNext version at a glance.
2. The `pr-` tags make the package hard to use.

## Compliance

- `scripts/bench-hash.sh` SHALL cover every file that determines the image's content.
- A published tag SHALL NOT be overwritten or pushed from anywhere but this repository's CI.
- `pr-` tags SHALL NOT be pushed from forks.

## References

- [REQ-001](../../specs/req-001-bench-image.md)
- `scripts/bench-hash.sh`, `scripts/tag-status.sh`, `.github/workflows/build.yml`

# ADR-005: Releases generated from the inputs

| Meta | Value |
|:-----|:------|
| **Status** | Accepted |
| **Date** | 2026-12-09 |
| **Author** | loxy (drafted with Claude) |

## Context

A builder of an image on this one can't see from outside what changed between two tags (REQ-001-P2): the tag names the ERPNext version and a hash of the inputs, the label `io.github.interlusion.erpnext-zoo.apps` and the SBOM only the image's own versions. The versions already have one home (`apps.json`, `build.env`, the README's table); a hand-kept list of changes would be another copy that drifts.

## Decision

1. **Every main tag gets a GitHub release**, created by the Build workflow on main after the push (`scripts/release.sh`). `pr-` tags get none.
2. **The release and its git tag carry the image tag's name** and point at the commit the image was built from (its label `org.opencontainers.image.revision`).
3. **The notes are generated, not written**: the image reference with digest, the attestation check, the versions that changed since the previous release (from `apps.json`, `build.env` and the `Containerfile` header of both commits), and the merged pull requests (GitHub's generated notes).
4. **The job runs on every main run that passed its check**, also when nothing was built, for the tag of main's current inputs: it gets a release unless it has one, so "Re-run failed jobs" or the next run with the same inputs makes up a failed one. Only that release is marked latest. Older tags are not looked at: GitHub refuses the workflow's token a git tag on a commit whose workflow files differ from main's (HTTP 403).
5. **No `CHANGELOG.md`.**

## Alternatives Considered

### Alternative 1: A hand-kept CHANGELOG.md

**Rejected because**: a third copy of the versions, and a step every update can forget.

### Alternative 2: Releases created by hand

**Rejected because**: the notes would repeat the inputs by hand; a forgotten release leaves a gap nobody notices.

## Consequences

### Positive

- One page per tag says what changed, how to pull it and how to verify it; `releases.atom` notifies whoever follows the repository.
- The notes can't contradict the inputs.

### Negative

- The Build workflow gets `contents: write` in one job.
- A release that failed and whose inputs changed before it was made up is created by hand (`scripts/release.sh <tag>` with a maintainer's login).
- A rebuild without a version change (`BENCH_BUILD`, a `Containerfile` change) shows no version row; its pull requests explain it.

## Reconsideration Triggers

Revisit this decision when:

1. Users need notes beyond versions and pull-request titles (migration steps, breaking changes).

## Compliance

- A release SHALL only be created for a published main tag, never for a `pr-` tag.
- A release's notes SHALL be generated from the inputs and the merged pull requests.

## References

- [ADR-001](ADR-001-tags-from-the-inputs.md), [REQ-001](../../specs/req-001-bench-image.md)
- `scripts/release.sh`, `.github/workflows/build.yml`

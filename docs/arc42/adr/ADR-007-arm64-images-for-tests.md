# ADR-007: arm64 images for tests, built locally

| Meta | Value |
|:-----|:------|
| **Status** | Proposed |
| **Date** | 2026-12-24 |
| **Author** | loxy (drafted with Claude) |

## Context

The image is built for linux/amd64 only, the platform Interlusion runs ([ADR-004](ADR-004-for-our-own-use.md), decision 3). On an arm64 development machine without emulation it can't be built, tested or run, so a change to the bench is tried in CI only, and a local test site has to use another image with other apps.

Nothing in the recipe needs amd64. `frappe/base`, `frappe/build` and the site test's MariaDB and Redis are published for arm64 under the same digests. Tried on 2026-12-24 with ERPNext 16.64.0 on an arm64 machine with 8 cores: the build took about 6 minutes, the smoke test passed, and so did the site test, up to one check. Frappe requires PlutoPrint, the default PDF generator of a new site, only where it has a wheel, which linux/arm64 lacks, and prints with Chrome there.

## Decision

1. **An arm64 machine builds its own image from the same inputs**: `make build`, `make smoke-test` and `make site-test` follow the platform of the machine they run on.
2. **Its tag is the inputs' tag with `-arm64` at the end**, so it is never taken for the published image of the same inputs.
3. **It is for tests only and never published.** CI builds, tests, scans, attests and publishes linux/amd64 as before; decision 3 of ADR-004 holds for what is published.
4. **The site test accepts Chrome for PlutoPrint** only on a platform for which Frappe doesn't require PlutoPrint. On amd64 a missing PlutoPrint still fails it.

## Alternatives Considered

### Alternative 1: One tag for both platforms

**Rejected because**: the amd64 image, which is run, would wait for the arm64 build and its tests, which nobody runs; and the digest an image built on this one pins would name an index instead of the image.

### Alternative 2: CI publishes the arm64 image under a tag of its own

**Rejected because**: it needs a second build, test, scan, attestation and clean-up in the workflows, for an image a machine builds itself in minutes.

### Alternative 3: Test on ERPNext's official image

`frappe/erpnext` is published for arm64.

**Rejected because**: it lacks the other apps, Ghostscript and this recipe's changes, which are what a test of the bench is about.

## Consequences

### Positive

- A change to the bench can be built and tested before the push, on either platform.
- A local site can run the bench that is published, app by app at the same versions.

### Negative

- PDFs printed with a site's default generator can look different than on amd64.
- Nothing tests the arm64 build regularly: an app that doesn't build there shows at the next local build.
- `scripts/build.sh` is an input of the tag, so this change makes a new tag with the same versions.

## Reconsideration Triggers

Revisit this decision when:

1. A site runs on arm64 for more than tests.
2. More than one machine needs the arm64 image, or CI does.
3. PlutoPrint is published for linux/arm64: decision 4 then has no effect and can go.

## Compliance

- The Build workflow SHALL publish linux/amd64 images only.
- `scripts/build.sh` SHALL give an arm64 image a tag that ends in `-arm64`.

## References

- [ADR-001](ADR-001-tags-from-the-inputs.md), [ADR-004](ADR-004-for-our-own-use.md)
- `scripts/build.sh`, `Makefile`, `scripts/site-test-site.py`

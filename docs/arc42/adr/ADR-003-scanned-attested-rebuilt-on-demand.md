# ADR-003: Scanned, attested, rebuilt on demand

| Meta | Value |
|:-----|:------|
| **Status** | Proposed |
| **Date** | 2026-12-09 |
| **Author** | loxy (drafted with Claude) |

## Context

The image holds Debian packages from `frappe/base`, several hundred Python and Node packages and the apps' code. Vulnerabilities are found in such packages every week, also after an image is built. Most can only be fixed upstream; the image takes the fix with a new pin. A user of the image needs to know where it came from and what is in it.

The OS packages come from `frappe/base`, pinned by digest, which follows Frappe's releases; Debian publishes security updates in between. The apps' Python and Node dependencies and Ghostscript are resolved when the image is built.

## Decision

1. **Every build is scanned** for known vulnerabilities (Trivy, pinned by digest), and the results go to the repository's code scanning. A finding doesn't fail the build.
2. **Main's image is scanned again weekly**, so vulnerabilities found after the build show up too.
3. **Every published tag gets a provenance attestation and a CycloneDX SBOM attestation**, signed through GitHub's artifact attestations and stored with the image in the registry.
4. **Debian's pending updates are installed at build time**, on top of `frappe/base`, in a layer of their own (`apt-get upgrade`), so the OS packages are as current as the day of the build.
5. **A rebuild without a pin change** by raising `BENCH_BUILD` in `build.env`, an input of the tag ([ADR-001](ADR-001-tags-from-the-inputs.md)): the apps' dependencies, Debian's updates and Ghostscript are resolved again.
6. **No scheduled rebuild.** An image keeps its packages until an input changes.

## Alternatives Considered

### Alternative 1: Fail the build on high or critical findings

**Rejected because**: most findings can't be fixed here; a failing build would block every pin update, also the one that brings the fix.

### Alternative 2: Scheduled rebuilds

**Rejected because**: a new tag every week with content nobody reviewed, for every image built on it.

### Alternative 3: Only the OS packages of the `frappe/base` digest

**Rejected because**: a fixed Debian vulnerability would stay in the image until frappe_docker's next release, and a `BENCH_BUILD` rebuild couldn't take it. Pinning to the digest alone made the OS packages depend on the pins only; with the updates they depend on the day of the build too, but a tag is built once, so that shows only between a pull request's image and main's.

### Alternative 4: Pin apt's Ghostscript version

**Rejected because**: Debian drops old versions from its mirror, so a pin would break builds; decision 4 deliberately lets a `BENCH_BUILD` rebuild take a newer Ghostscript with its security fixes, and the smoke test checks the PDF/A-3 conversion. Revisit with trigger 3.

## Consequences

### Positive

- Findings are visible without a paid plan; users can verify origin and contents.
- A Debian security fix reaches the image with the next build, or a `BENCH_BUILD` rebuild.
- A fixed dependency can reach the image without waiting for a new ERPNext release.

### Negative

- Code scanning lists findings that can't be fixed here; they are dismissed or wait for upstream.
- The same inputs built on two days get different OS packages (the pull request's image and main's); an update can change the image under the frappe/base pin, which the smoke and site tests check.
- The SBOM attestation fails if the SBOM exceeds 16 MB (GitHub's limit).
- The attestations follow the push, in a job of their own that runs none of the apps' code. When that job fails, "Re-run failed jobs" attests the pushed digest; a full re-run finds the tag published and builds nothing, which would leave it unattested.

## Reconsideration Triggers

Revisit this decision when:

1. A Debian update breaks the image (smoke or site test) or the apps.
2. GitHub's attestations or code scanning stop being free for public repositories.
3. A Ghostscript update breaks the PDF/A-3 conversion.

## Compliance

- A tag SHALL NOT be published without its scan, provenance and SBOM steps having run.
- `BENCH_BUILD` SHALL go back to 1 with a new ERPNext pin.

## References

- [REQ-001](../../specs/req-001-bench-image.md)
- `.github/workflows/build.yml`, `.github/workflows/scan.yml`, `build.env`

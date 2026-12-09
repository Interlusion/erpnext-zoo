# ADR-003: Scanned, attested, rebuilt on demand

| Meta | Value |
|:-----|:------|
| **Status** | Proposed |
| **Date** | 2026-12-09 |
| **Author** | loxy (drafted with Claude) |

## Context

The image holds Debian packages from `frappe/base`, several hundred Python and Node packages and the apps' code. Vulnerabilities are found in such packages every week, also after an image is built. Most can only be fixed upstream; the image takes the fix with a new pin. A user of the image needs to know where it came from and what is in it.

The OS packages come from `frappe/base`, pinned by digest; the apps' Python and Node dependencies and Ghostscript are resolved when the image is built.

## Decision

1. **Every build is scanned** for known vulnerabilities (Trivy, pinned by digest), and the results go to the repository's code scanning. A finding doesn't fail the build.
2. **Main's image is scanned again weekly**, so vulnerabilities found after the build show up too.
3. **Every published tag gets a provenance attestation and a CycloneDX SBOM attestation**, signed through GitHub's artifact attestations and stored with the image in the registry.
4. **A rebuild without a pin change** by raising `BENCH_BUILD` in `build.env`, an input of the tag ([ADR-001](ADR-001-tags-from-the-inputs.md)): the apps' dependencies and Ghostscript are resolved again. The OS packages change only with a new `frappe/base` pin.
5. **No scheduled rebuild.** An image keeps its packages until an input changes.

## Alternatives Considered

### Alternative 1: Fail the build on high or critical findings

**Rejected because**: most findings can't be fixed here; a failing build would block every pin update, also the one that brings the fix.

### Alternative 2: Scheduled rebuilds

**Rejected because**: a new tag every week with content nobody reviewed, for every image built on it.

### Alternative 3: Install Debian's updates at build time

**Not decided**: fresher OS packages, but the build then depends on the day, and `frappe/base` follows Frappe's releases closely. Revisit with trigger 1.

## Consequences

### Positive

- Findings are visible without a paid plan; users can verify origin and contents.
- A fixed dependency can reach the image without waiting for a new ERPNext release.

### Negative

- Code scanning lists findings that can't be fixed here; they are dismissed or wait for upstream.
- The SBOM attestation fails if the SBOM exceeds 16 MB (GitHub's limit).

## Reconsideration Triggers

Revisit this decision when:

1. A critical OS vulnerability stays open in `frappe/base` for more than two weeks.
2. GitHub's attestations or code scanning stop being free for public repositories.

## Compliance

- A tag SHALL NOT be published without its scan, provenance and SBOM steps having run.
- `BENCH_BUILD` SHALL go back to 1 with a new ERPNext pin.

## References

- [REQ-001](../../specs/req-001-bench-image.md)
- `.github/workflows/build.yml`, `.github/workflows/scan.yml`, `build.env`

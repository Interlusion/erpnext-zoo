# ADR-004: Built for our own use

| Meta | Value |
|:-----|:------|
| **Status** | Proposed |
| **Date** | 2026-12-09 |
| **Author** | loxy (drafted with Claude) |

## Context

Interlusion builds its own ERPNext image on this one, with its own apps and scripts, in a private repository. This repository is public for the build minutes and GitHub's security features for public repositories, not to offer a distribution. A distribution for any company (like encircle360's erpnext_germanized) means supporting other companies' needs: more apps, platforms, examples, questions.

## Decision

1. **The app set, the versions and the update pace follow what Interlusion runs.** The image built on this one decides which apps are in `apps.json`; this repository checks only how they are pinned.
2. **No support**: the README says so; issues and pull requests are read, not committed to. Security reports go through GitHub's private vulnerability reporting (`SECURITY.md`).
3. **linux/amd64 only**, the platform Interlusion runs.
4. **MIT** for this repository; the apps in the image keep their own licences, listed in the README.
5. **Nothing about the sites** of any user of the image goes into this repository: no hostnames, companies, master data or deployment details.

## Alternatives Considered

### Alternative 1: A distribution for German companies

**Rejected because**: its upkeep is support for others; erpnext_germanized already offers one.

### Alternative 2: A private repository

**Rejected because**: the build minutes come from a monthly allowance, and code scanning alerts and artifact attestations need a public repository on GitHub's Free plan.

## Consequences

### Positive

- One app set to build, test and update.

### Negative

- Anyone can see which apps and versions Interlusion runs, and when it updates.
- The image distributes GPL software: its sources must stay available for every tag (the apps' public release tags, this repository).

## Reconsideration Triggers

Revisit this decision when:

1. Others start depending on the image in a way that can't be ignored.

## Compliance

- The README SHALL say that there is no support.
- No commit SHALL hold details of a site that uses the image.

## References

- [README](../../../README.md), [SECURITY.md](../../../SECURITY.md)

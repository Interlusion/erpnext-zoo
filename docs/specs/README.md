# Requirement Specifications

Each `req-NNN-name.md` is the canonical requirement set for one area: URS (what is needed), PRS (what is built, each with a Definition of Done) and the acceptance criteria.

| Spec | Area | Status |
|:--|:--|:--|
| [REQ-001](req-001-bench-image.md) | The bench image: versions, tags, verification, publication, origin, vulnerabilities, update notices, releases | Baselined |

## IDs

Requirement, user story and persona IDs always carry the spec's ID: `REQ-001-PRS-F003`, never a bare `PRS-F003`. The project code is **ZOO**: outside this repository, IDs carry it (`ZOO-REQ-001-PRS-F003`, `ZOO-ADR-001`). The code never changes, since other repositories cite it.

## Changes

A **substantive change** adds, removes or rewords a requirement, or changes a term so that a requirement covers other cases; a typo, a link, formatting, a case's key or clearer wording keeps the meaning and isn't one. The spec's `Date` is the date of its last change.

- **Draft:** a spec is Draft until the maintainer accepts it, and edited in place.
- **Baselined:** still edited in place, as the image has no version of its own that a change could wait for; a substantive change raises the spec's `Version`, and its commit says why. There is no decision log beside it.

From baseline on, requirement IDs are never renumbered or reused: a removed requirement's ID stays retired, as tests, code comments, commit messages and other repositories cite it.

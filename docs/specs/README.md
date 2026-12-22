# Requirement Specifications

Each `req-NNN-name.md` is the canonical requirement set for one area: URS (what is needed), PRS (what is built, each with a Definition of Done) and the acceptance criteria.

| Spec | Area | Status |
|:--|:--|:--|
| [REQ-001](req-001-bench-image.md) | The bench image: versions, tags, verification, publication, origin, vulnerabilities, update notices, releases | Baselined |

## IDs

Requirement, user story and persona IDs always carry the spec's ID: `REQ-001-PRS-F003`, never a bare `PRS-F003`, and each is cited by name, never as a range, so that a search finds every mention. This holds in the spec, the other docs, code comments, tests and commit messages.

The cases of a Definition of Done have keys: `D001` in the spec itself, `REQ-001-D001` everywhere else in this repository. A new case takes the header's `Next case key`, which then moves up one; a reworded case keeps its key, and a dropped case's key is never given again. The spec names no test: each test names the cases it proves, those for which it would fail if the case broke, in a comment above it (`# REQ-001-D001`), and a case that is checked by looking is marked "(inspection)" at its end. A case over a set ("each app") is proven only by tests that cover every member. `scripts/check-specs.sh` checks the keys and the citations.

The tests are the script tests (`tests/scripts.sh`), the smoke and site tests (`scripts/`) and steps of the Build workflow.

The project code is **ZOO**. Outside this repository, IDs carry it: `ZOO-REQ-001-PRS-F003`, `ZOO-REQ-001-D001` for a case, `ZOO-ADR-001`. The code never changes, since other repositories cite it.

The docs cite the IDs of these projects, with their code in front:

| Code | Project | Repository |
|:--|:--|:--|
| HAFL | Haflinger | https://github.com/Interlusion/haflinger |
| SADL | Haflinger Saddle | https://github.com/Interlusion/haflinger-saddle |

A code goes into this table before its first citation, and its row goes when nothing cites it any more.

## Changes

A **substantive change** adds, removes or rewords a requirement, or changes a term so that a requirement covers other cases; a typo, a link, formatting, a case's key or clearer wording keeps the meaning and isn't one. The spec's `Date` is the date of its last change.

- **Draft:** a spec is Draft until the maintainer accepts it, and edited in place.
- **Baselined:** still edited in place, as the image has no version of its own that a change could wait for; a substantive change raises the spec's `Version`, and its commit says why. There is no decision log beside it.

From baseline on, requirement IDs are never renumbered or reused: a removed requirement's ID stays retired, as tests, code comments, commit messages and other repositories cite it.

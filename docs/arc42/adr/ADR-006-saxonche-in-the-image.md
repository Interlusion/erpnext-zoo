# ADR-006: saxonche in the image, beside the GPL apps

| Meta | Value |
|:-----|:------|
| **Status** | Accepted |
| **Date** | 2026-12-10 |
| **Author** | loxy (drafted with Claude) |

## Context

haflinger_saddle (GPL-3.0) replaces eu_einvoice. It depends on Haflinger (Apache-2.0), which validates incoming e-invoices against the official rules with [saxonche](https://pypi.org/project/saxonche/), SaxonC-HE by Saxonica. Saxon's own code is under the MPL-2.0, and most of its files are marked "Incompatible With Secondary Licenses", which switches off the MPL's path to combining them with GPL code. Saxonica neither allows nor forbids using it beside GPL code and offers no extra permission (haflinger-saddle's backlog, ITEM-002).

saxonche isn't new in the image: eu_einvoice (GPL-3.0) requires `saxonche>=12.5.0,<13.0.0`, and the tags published with it hold saxonche 12.10.1 (their SBOMs), without notices, as that wheel has none either. eu_einvoice imports it into the process of ERPNext (`eu_einvoice/schematron/__init__.py`). The question below therefore applied before this change, and more directly.

The image is published on ghcr.io, so it conveys ERPNext, haflinger_saddle and saxonche together. Running them is unconditional under the GPL (sections 2 and 9); conveying them together is where the question arises.

Haflinger never loads saxonche in its caller's process: a worker, a new Python interpreter started with `subprocess`, compiles and runs the stylesheets, and only text passes between them over pipes (HAFL-ADR-010, `haflinger/_saxon.py`). The processes of ERPNext and haflinger_saddle therefore never hold Saxon's code.

The saxonche wheel holds no licence files or notices, although it contains, besides Saxon, the JLine 2 and XML Resolver libraries, ICU4J, GraalVM Community Edition's Native Image runtime and parts of the OpenJDK class library.

## Decision

1. **The image holds saxonche** with Haflinger and haflinger_saddle, and is published as every other tag.
2. **The basis is aggregation**: saxonche runs only in Haflinger's worker process, which exchanges text with the process of the GPL apps; it is not combined with them into one program. This reading of the GPL is not confirmed by a lawyer.
3. **The image carries the notices** the wheel lacks: [LICENSES/saxonche/](../../../LICENSES/saxonche/README.md) (Saxonica's notices, GraalVM CE's, OpenJDK's, ICU4J's), copied to `/usr/local/share/licenses/saxonche/`, an input of the tag. They are compiled for one saxonche version, which the smoke test compares with the image's.
4. **The README names Saxon** as Saxonica asks of a product that includes or requires it: "The Saxon XSLT and XQuery Processor from Saxonica Limited", with `https://www.saxonica.com/`.

## Alternatives Considered

### Alternative 1: Wait for a lawyer's answer before publishing

**Rejected because**: the switch from eu_einvoice would wait an open time; running the image is unaffected either way, and the separate process is the boundary such an answer would examine first.

### Alternative 2: An image without saxonche

**Rejected because**: Haflinger requires it; without it, incoming e-invoices can't be checked against the official rules, which no other engine runs today.

### Alternative 3: Keep eu_einvoice

**Rejected because**: the image built on this one moves to haflinger_saddle (ADR-004: the app set follows what Interlusion runs). It wouldn't avoid the question either: eu_einvoice brings saxonche too, and loads it in ERPNext's process.

### Alternative 4: A commercial Saxon licence

**Rejected because**: it fits a closed product; every user of a public image would need one.

## Consequences

### Positive

- The image has outgoing and incoming XRechnung and ZUGFeRD with the official rules.
- Whoever receives the image gets the notices of what saxonche contains, which the tags with eu_einvoice lack.
- ERPNext's processes no longer load saxonche.

### Negative

- Publishing rests on an unconfirmed reading of the GPL.
- A new saxonche version fails the smoke test until its components are checked and the notices updated.

## Reconsideration Triggers

Revisit this decision when:

1. A lawyer or Saxonica answers whether the separate process suffices.
2. Haflinger loads saxonche in its caller's process again, or another engine replaces Saxon.
3. Saxonica changes Saxon's licence or its marking.

## Compliance

- The smoke test SHALL fail when importing haflinger_saddle and Haflinger loads saxonche into the process.
- The smoke test SHALL fail when the notices are missing from the image or were compiled for another saxonche version.

## References

- [LICENSES/saxonche/](../../../LICENSES/saxonche/README.md), [README](../../../README.md#whats-in-it)
- [ADR-004](ADR-004-for-our-own-use.md)
- SADL-ITEM-002 (haflinger_saddle's backlog) and HAFL-ADR-010, in their repositories ([codes](../../specs/README.md#ids))

# ERPNext Zoo

The ERPNext bench image Interlusion builds its own ERPNext image on: Frappe, ERPNext and German bookkeeping apps, baked in at build time on frappe_docker's `frappe/base`, every app pinned to a release tag.

`ghcr.io/interlusion/erpnext-zoo:<tag>`, linux/amd64.

> **Built for our own use, without support.** The app set, the versions and the update pace follow what we run. You may use the image or the recipe under the licences below, but we make no promise about either; issues and pull requests are read, not committed to.

## What's in it

The apps of [apps.json](apps.json), installed in this order after Frappe, at the versions of main; CI checks that this table matches `apps.json` and `build.env`. An image's own versions are in its label `io.github.interlusion.erpnext-zoo.apps` and its SBOM.

| App | Version | Licence | Purpose |
|:--|:--|:--|:--|
| [frappe](https://github.com/frappe/frappe) | `v16.68.0` | MIT | Framework |
| [erpnext](https://github.com/frappe/erpnext) | `v16.64.0` | GPL-3.0 | ERP |
| [erpnext_germany](https://github.com/alyf-de/erpnext_germany) | `v16.7.0` | GPL-3.0 | Summen- und Saldenliste, Zusammenfassende Meldung, EU VAT-ID check, GDPdU export, employment contracts |
| [erpnext_datev](https://github.com/alyf-de/erpnext_datev) | `v16.1.0` | GPL-3.0 | DATEV CSV export |
| [haflinger_saddle](https://github.com/Interlusion/haflinger-saddle) | `v0.8.0` | GPL-3.0 | XRechnung / ZUGFeRD, outgoing and incoming, on [Haflinger](https://pypi.org/project/haflinger/); both young, still in development |
| [banking](https://github.com/alyf-de/banking) | `v16.8.0` | GPL-3.0 | EBICS bank connection (paid subscription), bank reconciliation |
| [simple_subscription](https://github.com/alyf-de/simple_subscription) | `v16.1.0` | MIT | Recurring invoices |

Built on `frappe/base:v16.68.0` and `frappe/build:v16.68.0` (by digest, [build.env](build.env)) from frappe_docker `v4.4.1+f16`'s recipe.

banking depends on [fintech](https://www.joonis.de/fintech/) by joonis, under its own licence ("Free To Use But Restricted"); its licence text is in the image with the package (`fintech-*.dist-info/licenses/LICENSE.txt`). Its EBICS module is limited without a paid licence key.

haflinger_saddle depends on [Haflinger](https://pypi.org/project/haflinger/) (Apache-2.0 with data under other licences, listed in its package metadata), which validates incoming e-invoices with [saxonche](https://pypi.org/project/saxonche/), The Saxon XSLT and XQuery Processor from Saxonica Limited (<https://www.saxonica.com/>), open source under the Mozilla Public License 2.0. The wheel carries no licence files or notices; the image carries them for what it contains (Saxon, GraalVM Community Edition, OpenJDK, ICU4J) in `/usr/local/share/licenses/saxonche/`, from [LICENSES/saxonche/](LICENSES/saxonche/README.md). saxonche runs only in a process of its own that Haflinger starts ([ADR-006](docs/arc42/adr/ADR-006-saxonche-in-the-image.md)).

Besides frappe_docker's layered image, the image has Ghostscript (PDF/A-3 for haflinger_saddle's ZUGFeRD PDFs); where an app's range would move one of Frappe's requirements, the build caps it (none at the moment, [ADR-002](docs/arc42/adr/ADR-002-frappe-requirements-win.md)). The [Containerfile](Containerfile) header lists every deviation from frappe_docker.

## Tags

- **`<ERPNext version>-<hash>`**, e.g. `16.63.0-d2f2f87ca8e793ed`: built from main. The hash covers every input ([scripts/bench-hash.sh](scripts/bench-hash.sh)), so the same inputs give the same tag; a tag is built once and never overwritten. `make tag` prints the tag of a checkout.
- **`pr-<ERPNext version>-<hash>`**: built from a pull request, to test an image built on it before the merge. Not for use: deleted with its attestations by the monthly cleanup once it is 30 days old, so 30 to about 60 days after the push (`cleanup.yml`).

There is no `latest` tag. The newest main tag is the [latest release](https://github.com/Interlusion/erpnext-zoo/releases/latest), whose notes give its digest. Refer to a tag by its digest.

Every main tag has a [release](https://github.com/Interlusion/erpnext-zoo/releases) of the same name: digest, attestation check, the versions changed since the previous release and the merged pull requests, generated from the inputs ([ADR-005](docs/arc42/adr/ADR-005-releases-generated-from-the-inputs.md)). Follow `releases.atom` to hear about new tags.

## Using it

The image ends with the bench: it declares no volume, entrypoint or command, so an image built on it can still add apps and write to `sites/`. That image then declares them, as frappe_docker's layered image does:

```Dockerfile
FROM ghcr.io/interlusion/erpnext-zoo:<tag>@sha256:<digest>
# … your additions …
VOLUME ["/home/frappe/frappe-bench/sites", "/home/frappe/frappe-bench/logs"]
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["start.sh"]
```

It runs as frappe_docker's images do (backend, websocket, workers, scheduler; [frappe_docker](https://github.com/frappe/frappe_docker)).

## Verifying

No tag is published untested: CI runs a smoke test of the image and a site test, a site with every app created afresh and moved from the previous main tag, migrated, printed from and served through nginx, with an e-invoice made and received ([REQ-001](docs/specs/req-001-bench-image.md), REQ-001-PRS-F004 and REQ-001-PRS-F013).

Each main and pull-request tag is published with a provenance attestation and a CycloneDX SBOM, signed through GitHub's artifact attestations. For a main tag:

```bash
gh attestation verify oci://ghcr.io/interlusion/erpnext-zoo:<tag> \
  --repo Interlusion/erpnext-zoo --source-ref refs/heads/main
gh attestation verify oci://ghcr.io/interlusion/erpnext-zoo:<tag> \
  --repo Interlusion/erpnext-zoo --source-ref refs/heads/main \
  --predicate-type https://cyclonedx.org/bom
```

`--repo` accepts only attestations signed by this repository's workflows, `--source-ref` only those of a build of main; leave it out for a `pr-` tag. CI runs the same check right after signing.

Known vulnerabilities of the image are in the repository's code scanning, from the build and from a weekly scan of main's image.

## Updates

New tags follow upstream: every Monday `updates.yml` proposes the due bumps of ERPNext, the apps and the base images ([when an update is due](docs/guides/maintaining.md#2-updates)). A merged bump publishes a new tag with its release; follow `releases.atom` to hear about it, and move a site to it as [Building on the image, "Move to a new tag"](docs/guides/building-on-the-image.md#6-move-to-a-new-tag) describes.

## Docs

[docs/](docs/README.md): [building your own image on it](docs/guides/building-on-the-image.md), [maintaining it](docs/guides/maintaining.md) (CI, updates), the requirements ([REQ-001](docs/specs/req-001-bench-image.md)) and the decisions ([ADRs](docs/arc42/adr/README.md)).

## Sources and licences

This repository is MIT ([LICENSE](LICENSE)); the Containerfile and `resources/` derive from [frappe_docker](https://github.com/frappe/frappe_docker), MIT ([LICENSES/frappe_docker-MIT.txt](LICENSES/frappe_docker-MIT.txt)). The image holds the apps above under their own licences. The source of every image: the commit in its label `org.opencontainers.image.revision`, whose `apps.json` and `build.env` name the public release tags it was built from.

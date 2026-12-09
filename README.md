# ERPNext Zoo

The ERPNext bench image Interlusion builds its own ERPNext image on: Frappe, ERPNext and German bookkeeping apps, baked in at build time on frappe_docker's `frappe/base`, every app pinned to a release tag.

`ghcr.io/interlusion/erpnext-zoo:<tag>`, linux/amd64.

> **Built for our own use, without support.** The app set, the versions and the update pace follow what we run. You may use the image or the recipe under the licences below, but we make no promise about either; issues and pull requests are read, not committed to.

## What's in it

The apps of [apps.json](apps.json), installed in this order after Frappe, at the versions of main; CI checks that this table matches `apps.json` and `build.env`. An image's own versions are in its label `io.github.interlusion.erpnext-zoo.apps` and its SBOM.

| App | Version | Licence | Purpose |
|:--|:--|:--|:--|
| [frappe](https://github.com/frappe/frappe) | `v16.65.0` | MIT | Framework |
| [erpnext](https://github.com/frappe/erpnext) | `v16.63.0` | GPL-3.0 | ERP |
| [erpnext_germany](https://github.com/alyf-de/erpnext_germany) | `v16.3.0` | GPL-3.0 | Summen- und Saldenliste, Zusammenfassende Meldung, EU VAT-ID check, GDPdU export |
| [erpnext_datev](https://github.com/alyf-de/erpnext_datev) | `v16.1.0` | GPL-3.0 | DATEV CSV export |
| [eu_einvoice](https://github.com/alyf-de/eu_einvoice) | `v16.4.0` | GPL-3.0 | XRechnung / ZUGFeRD |
| [banking](https://github.com/alyf-de/banking) | `v16.8.0` | GPL-3.0 | CAMT/MT940 import, reconciliation |
| [simple_subscription](https://github.com/alyf-de/simple_subscription) | `v16.1.0` | MIT | Recurring invoices |

Built on `frappe/base:v16.65.0` and `frappe/build:v16.65.0` (by digest, [build.env](build.env)) from frappe_docker `v4.4.0+f16`'s recipe.

banking depends on [fintech](https://www.joonis.de/fintech/) by joonis, under its own licence ("Free To Use But Restricted"); its licence text is in the image with the package (`fintech-*.dist-info/licenses/LICENSE.txt`). Its EBICS module is limited without a paid licence key.

Besides frappe_docker's layered image, the image has Ghostscript (PDF/A-3 for ZUGFeRD); where an app's range would move one of Frappe's requirements, the build caps it (none at the moment, [ADR-002](docs/arc42/adr/ADR-002-frappe-requirements-win.md)). The [Containerfile](Containerfile) header lists every deviation from frappe_docker.

## Tags

- **`<ERPNext version>-<hash>`**, e.g. `16.60.0-7ac90777a2f11f50`: built from main. The hash covers every input ([scripts/bench-hash.sh](scripts/bench-hash.sh)), so the same inputs give the same tag; a tag is built once and never overwritten. `make tag` prints the tag of a checkout.
- **`pr-<ERPNext version>-<hash>`**: built from a pull request, to test an image built on it before the merge. Not for use: deleted with its attestations 30 days after the push (`cleanup.yml`, monthly).

There is no `latest`. Refer to a tag by its digest.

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

No tag is published untested: CI runs a smoke test of the image and a site test, a site with every app created afresh and moved from the previous main tag, migrated, printed from and served through nginx ([REQ-001](docs/specs/req-001-bench-image.md), PRS-F004 and PRS-F013).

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

`updates.yml` runs every Monday and keeps one issue, "Upstream updates available", with every newer release within the pinned major versions. The run fails when an app other than ERPNext has a newer release, when the ERPNext pin is older than 30 days and a newer one exists, or when a lookup failed. Frappe, the base images and frappe_docker follow ERPNext and are only listed.

Updating ERPNext:

1. Pick the ERPNext release and the Frappe release it was built with: the frappe_docker release run pushes `frappe/erpnext:<erpnext version>` together with `frappe/base:<frappe version>` and `frappe/build:<frappe version>`; compare their push times on Docker Hub.
2. Set the erpnext tag in `apps.json`. In `build.env`, set `FRAPPE_BRANCH`, `BASE_TAG` and `BUILD_TAG` to the Frappe tag and `BENCH_BUILD` to 1; then `make pin-bases` writes the digests.
3. Check each app for a release that supports the new version.
4. If the issue lists a newer frappe_docker, compare its `images/layered/Containerfile` and `resources/core/` with the release named in the `Containerfile` header: take over what changed, re-vendor `resources/`, and name the new release in the header.

A rebuild for a security fix without a pin change: raise `BENCH_BUILD` by one. The apps' Python and Node dependencies and Ghostscript are resolved again; the OS packages of `frappe/base` change only with its pin.

Commands: `make help`. `make check` runs CI's checks; `make build` needs an amd64 host, CI is the normal path.

## Docs

[docs/](docs/README.md): [building your own image on it](docs/guides/building-on-the-image.md), the requirements ([REQ-001](docs/specs/req-001-bench-image.md)) and the decisions ([ADRs](docs/arc42/adr/README.md)).

## Sources and licences

This repository is MIT ([LICENSE](LICENSE)); the Containerfile and `resources/` derive from [frappe_docker](https://github.com/frappe/frappe_docker), MIT ([LICENSES/frappe_docker-MIT.txt](LICENSES/frappe_docker-MIT.txt)). The image holds the apps above under their own licences. The source of every image: the commit in its label `org.opencontainers.image.revision`, whose `apps.json` and `build.env` name the public release tags it was built from.

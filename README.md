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
| [banking](https://github.com/alyf-de/banking) | `v16.8.0` | GPL-3.0 | EBICS bank connection (paid subscription), bank reconciliation |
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

`updates.yml` runs every Monday and keeps one issue, "Upstream updates available", with every newer release within the pinned major versions. An update is due when an app other than ERPNext has a newer release, or when the ERPNext pin is older than 30 days and a newer one exists; the run fails then, and when a lookup failed. Frappe, the base images and frappe_docker follow ERPNext and are only listed; but a base image whose tag frappe_docker re-pushed (a new digest, with Debian or Python fixes, say) is due, and the bump writes the new digests.

When something is due, the same run opens or refreshes one pull request from the branch `update/pins` with the due bumps (`scripts/check-updates.sh --write`, also by hand) and starts Build on it. It never overwrites a commit of yours on that branch. For a `pr-` image, close and reopen the pull request: one opened by the workflow starts no `pull_request` run. Where Actions may not create pull requests (the setting "Allow GitHub Actions to create and approve pull requests", which an organisation can lock), the issue links the branch's pull request instead, to open by hand.

An ERPNext bump takes the Frappe release its official image `frappe/erpnext:<version>` was built with (the build argument `FRAPPE_BRANCH` in that image's provenance), sets `FRAPPE_BRANCH`, `BASE_TAG` and `BUILD_TAG` to it and `BENCH_BUILD` to 1, and writes the base images' digests (`make pin-bases`). Before merging:

1. Check each app's release notes, and that every app has a release that supports the new ERPNext.
2. If the issue lists a newer frappe_docker, compare its `images/layered/Containerfile` and `resources/core/` with the release named in the `Containerfile` header: take over what changed, re-vendor `resources/`, and name the new release in the header. The bump doesn't do this.

A rebuild for a security fix without a pin change: raise `BENCH_BUILD` by one. The apps' Python and Node dependencies, Debian's updates on top of `frappe/base` and Ghostscript are resolved again.

Commands: `make help`. `make check` runs CI's checks; `make build` needs an amd64 host, CI is the normal path.

## Docs

[docs/](docs/README.md): [building your own image on it](docs/guides/building-on-the-image.md), the requirements ([REQ-001](docs/specs/req-001-bench-image.md)) and the decisions ([ADRs](docs/arc42/adr/README.md)).

## Sources and licences

This repository is MIT ([LICENSE](LICENSE)); the Containerfile and `resources/` derive from [frappe_docker](https://github.com/frappe/frappe_docker), MIT ([LICENSES/frappe_docker-MIT.txt](LICENSES/frappe_docker-MIT.txt)). The image holds the apps above under their own licences. The source of every image: the commit in its label `org.opencontainers.image.revision`, whose `apps.json` and `build.env` name the public release tags it was built from.

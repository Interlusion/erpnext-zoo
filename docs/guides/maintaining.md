# Maintaining the image

| Meta | Value |
|:-----|:------|
| **Author** | loxy (drafted with Claude) |
| **Audience** | The maintainer of this repository |

What CI checks, how the pins are updated and how to rebuild. Users of the image need the [README](../../README.md) and [Building on the image](building-on-the-image.md).

## 1. CI

| Workflow | When | Fails the run | Only reports |
|:--|:--|:--|:--|
| Build (`build.yml`), job check | Pull requests, pushes to main, by hand | Pins, vendored files, linters, the script tests, the tag lookup | |
| Build, job build | When the tag isn't published yet | Build, smoke test (and that it fails a broken image), site test fresh and from the previous main tag; nothing is pushed then | Vulnerability scan (code scanning, the run's log) |
| Build, job attest | After a push | Provenance and SBOM attestation and their check; the tag is published without a release then: "Re-run failed jobs" of that run. Once that is no longer possible, raise `BENCH_BUILD`: a full re-run or a later run finds the tag published and attests nothing | |
| Build, job release | Main, after the check passed | An image without verifiable attestations (see job attest); creating the release of main's tag ([ADR-005](../arc42/adr/ADR-005-releases-generated-from-the-inputs.md)); "Re-run failed jobs" repeats it. One still missing after main's inputs changed: `scripts/release.sh <tag>` with a maintainer's login | |
| Upstream updates (`updates.yml`) | Mondays 05:00 UTC, by hand | An update is due or a lookup failed (section 2) | The issue "Upstream updates available" |
| Scan (`scan.yml`) | Mondays 06:00 UTC, by hand | | Vulnerabilities of main's image found since its build (code scanning); the run's summary lists the high and critical ones with a fix (section 3) |
| Cleanup (`cleanup.yml`) | The 1st of each month, 06:00 UTC; by hand as a dry run | A failed lookup (deletes nothing then) | Deletes `pr-` images older than 30 days |
| Dependabot (`.github/dependabot.yml`) | Mondays | | Pull requests for the actions and the tool images |

Each workflow's header says the rest. `make check` runs the check job locally, without the registry lookup and without zizmor's check of the pinned actions on GitHub. That check can fail a pull request that changes nothing about the actions, when one of them gets a new advisory.

## 2. Updates

`updates.yml` runs every Monday and keeps one issue, "Upstream updates available", with every newer release within the pinned major versions. An update is due when an app other than ERPNext has a newer release, or when the pinned ERPNext release is older than 30 days (by its git tag) and a newer one exists; the run fails then, and when a lookup failed. Frappe, the base images and frappe_docker follow ERPNext and are only listed; but a base image whose tag frappe_docker re-pushed (a new digest, with Debian or Python fixes, say) is due, and the bump writes the new digests. The policy's code: `scripts/check-updates.sh`.

When something is due, the same run opens or refreshes one pull request from the branch `update/pins` with the due bumps (`scripts/check-updates.sh --write`, also by hand) and starts Build on it. It never overwrites a commit of yours on that branch. For a `pr-` image, close and reopen the pull request: one opened by the workflow starts no `pull_request` run. Where Actions may not create pull requests (the setting "Allow GitHub Actions to create and approve pull requests", which an organisation can lock), the issue links the branch's pull request instead, to open by hand.

An ERPNext bump takes the Frappe release its official image `frappe/erpnext:<version>` was built with (the build argument `FRAPPE_BRANCH` in that image's provenance), sets `FRAPPE_BRANCH`, `BASE_TAG` and `BUILD_TAG` to it and `BENCH_BUILD` to 1, and writes the base images' digests (`make pin-bases`). Before merging:

1. Check each app's release notes, and that every app has a release that supports the new ERPNext. An app on 0.x is bumped to a new minor as well, which may break.
2. If the issue lists a newer frappe_docker, compare its `images/layered/Containerfile` and `resources/core/` with the release named in the `Containerfile` header: take over what changed, re-vendor `resources/`, and name the new release in the header. The bump doesn't do this.

## 3. Rebuild without a pin change

For a security fix: raise `BENCH_BUILD` in `build.env` by one. The apps' Python dependencies, Debian's updates on top of `frappe/base` and Ghostscript are resolved again, under a new tag.

The summary of the weekly scan (`scan.yml`) says whether that helps. What brings a fix depends on where the package sits:

- **Debian**: a rebuild.
- **Python**: a rebuild, where the version ranges of Frappe and the apps allow the fixed version.
- **An app's `node_modules`**: a release of that app, as its `yarn.lock` names the versions; a rebuild installs the same ones.
- **`frappe/base`** (Node.js with npm): a new digest or tag of the base image.

## 4. Build and test on your machine

`make build`, then `make smoke-test` and `make site-test`, build the checkout's image for the machine they run on and test it as CI does. A build needs about 15 GB of free disk; on an arm64 machine with 8 cores it took about 6 minutes.

On an arm64 machine the image is `ghcr.io/interlusion/erpnext-zoo:<tag>-arm64`: the same inputs, for tests only, never published ([ADR-007](../arc42/adr/ADR-007-arm64-images-for-tests.md)). It differs from the published image in one point that shows: Frappe has no PlutoPrint on linux/arm64 and prints with Chrome where a site's default is PlutoPrint. How such a PDF looks is checked on amd64.

## References

- [AGENTS.md](../../AGENTS.md): the repository's rules and commands (`make help`)
- [REQ-001](../specs/req-001-bench-image.md): what each check verifies

# Bench Image — Requirement Specification

| Meta | Value |
|:-----|:------|
| **Status** | Accepted |
| **Version** | 0.1 |
| **Date** | 2026-12-22 |
| **Code** | ZOO |

## Intended Use

The bench image holds the Frappe framework, ERPNext and the apps of `apps.json`, installed at build time on frappe_docker's `frappe/base`, published publicly as `ghcr.io/interlusion/erpnext-zoo`. It is the base of other images, first Interlusion's own ERPNext image, which add their apps and scripts and run it. One maintainer keeps it, with AI agents doing much of the change work. Out of scope: running ERPNext, sites, their data and deployment; the choice of apps, which the image built on it makes ([ADR-004](../arc42/adr/ADR-004-for-our-own-use.md)); support for others; platforms other than linux/amd64. Key constraints: a published tag is never rebuilt, an image is verified before it is published, and the repository holds nothing about the sites of its users.

## Personas

### REQ-001-P1. The maintainer

- **Role**: Keeps the pins current and releases the image; maintains the image built on it as well.
- **Expectations**: An update is a small, reviewable change; the tag says which inputs made it.
- **Pain points**: ERPNext releases almost weekly; the apps release on their own schedules.
- **Underlying fear**: A broken or vulnerable image that every image built on it inherits unnoticed.

### REQ-001-P2. The builder of an image on it

- **Role**: Builds an image `FROM` this one, pinned by digest, and tests it on a site before deploying.
- **Expectations**: The image holds exactly what its tag stands for; its origin and contents can be checked.
- **Pain points**: Can't see from outside what changed between two tags.
- **Underlying fear**: Pulling an image that changed under the same tag, or that came from elsewhere.

## User Stories

- REQ-001-P1-1. As the maintainer, I need each tag to stand for exactly one set of inputs so that a published image never changes under its tag.
- REQ-001-P1-2. As the maintainer, I need an image verified before it is published so that a build that succeeded but lost an app or broke a dependency never reaches anyone.
- REQ-001-P1-3. As the maintainer, I need to hear about upstream releases that need action, without weekly noise.
- REQ-001-P1-4. As the maintainer, I need to see known vulnerabilities in the image, also those found after its build.
- REQ-001-P2-1. As the builder of an image on it, I need to test a change to the bench before it is merged, from my own pull request.
- REQ-001-P2-2. As the builder of an image on it, I need to verify where an image came from and what it contains.
- REQ-001-P2-3. As the builder of an image on it, I need to see what changed between two tags so that I know what to test before I move my pin.

## Requirement Rules

- SHALL = mandatory · SHOULD = recommended · MAY = optional
- Every SHALL verifiable (test / benchmark / inspection / analysis)
- One requirement = one idea

## Terms

- **Inputs**: the files that determine the image's content: `apps.json`, the settings in `build.env`, the `Containerfile` (without comments, with its parser directives), `scripts/build.sh` (without comments) and `resources/` (canonical list: `scripts/bench-hash.sh`). Workflows, checks and docs are not inputs.
- **Published**: pushed to `ghcr.io/interlusion/erpnext-zoo`.
- **Main tag**: a tag published from the main line, `<ERPNext version>-<hash>`; **pull-request tag**: `pr-<ERPNext version>-<hash>`.

## URS — Functional

#### REQ-001-URS-F001: Exact upstream versions

**Description**: The image SHALL be built from exact upstream versions: release tags or full commit identifiers for the framework and the apps, content digests for the base images.

**Related User Stories**: REQ-001-P1-1, REQ-001-P2-2 | **Rationale**: A moving reference builds different code from the same inputs.

#### REQ-001-URS-F002: One tag, one set of inputs

**Description**: Each published tag SHALL stand for exactly one set of inputs and SHALL never be replaced.

**Related User Stories**: REQ-001-P1-1 | **Rationale**: Images built on it pin a tag; a replaced tag would change their content without a change of theirs ([ADR-001](../arc42/adr/ADR-001-tags-from-the-inputs.md)).

#### REQ-001-URS-F003: Verified before publication

**Description**: An image SHALL be verified before it is published: the app set and versions, the install order, the framework's requirements, the tools of frappe_docker's layered image, PDF/A-3 conversion, and a site with every app, created afresh and moved from the previous main tag, that serves pages and runs jobs.

**Related User Stories**: REQ-001-P1-2 | **Rationale**: A build can succeed and still produce an image with a missing app, a stale version or a broken dependency; an app's install hook or patch fails only on a site.

#### REQ-001-URS-F004: Publication

**Description**: Main tags SHALL be published only from the main line. A pull request from a branch of the repository SHALL be able to publish a pull-request tag; a pull request from a fork SHALL NOT publish.

**Related User Stories**: REQ-001-P1-1, REQ-001-P2-1 | **Rationale**: Main tags must come from reviewed code; an image built on this one tests a bench change before the merge.

#### REQ-001-URS-F005: Upstream release notice

**Description**: At least once a week the maintainer SHALL be notified when an update is due (an app other than ERPNext has a newer release, or the ERPNext pin is older than 30 days and a newer release exists) or when the lookup failed; all newer releases within the pinned major versions SHALL be listed in one place, and what is due SHALL be proposed as a change that can be reviewed and merged.

**Related User Stories**: REQ-001-P1-3 | **Rationale**: No dependency bot covers Frappe, ERPNext, Frappe apps, the frappe base images or frappe_docker, and ERPNext releases too often to notify on every release.

#### REQ-001-URS-F006: PDF/A-3 conversion

**Description**: The image SHALL be able to convert PDFs to PDF/A-3, as the e-invoice apps need for ZUGFeRD.

**Related User Stories**: REQ-001-P1-2 | **Rationale**: Strict ZUGFeRD validators reject plain PDFs; `frappe/base` lacks the converter.

#### REQ-001-URS-F007: Verifiable origin and contents

**Description**: Each published image SHALL carry signed evidence of the repository, commit and workflow that built it, and a list of the packages it contains.

**Related User Stories**: REQ-001-P2-2 | **Rationale**: An image pulled by digest still needs proof that this repository built it, and a package list to check it against a vulnerability.

#### REQ-001-URS-F008: Known vulnerabilities visible

**Description**: Known vulnerabilities of the main line's image SHALL be visible to the maintainer, also those published after the image was built.

**Related User Stories**: REQ-001-P1-4 | **Rationale**: Vulnerabilities are found every week; most are fixed upstream and reach the image with a new pin ([ADR-003](../arc42/adr/ADR-003-scanned-attested-rebuilt-on-demand.md)).

#### REQ-001-URS-F009: Changes between tags visible

**Description**: For each main tag, a builder of an image on it SHALL be able to see which versions changed since the previous main tag and which changes were merged, without reading the repository's history.

**Related User Stories**: REQ-001-P2-3 | **Rationale**: The tag names only the ERPNext version; the image's label and SBOM list its own versions, not what changed ([ADR-005](../arc42/adr/ADR-005-releases-generated-from-the-inputs.md)).

## URS — Non-Functional

#### REQ-001-URS-NF001: Framework dependency integrity

**Description**: The image SHALL satisfy every Python dependency version the Frappe framework declares, also when an app declares a conflicting range.

**Related User Stories**: REQ-001-P1-2 | **Rationale**: The framework is tested against its own pins; apps are not ([ADR-002](../arc42/adr/ADR-002-frappe-requirements-win.md)).

#### REQ-001-URS-NF002: Platform

**Description**: The image SHALL run on linux/amd64.

**Related User Stories**: REQ-001-P2-1 | **Rationale**: The platform its users run ([ADR-004](../arc42/adr/ADR-004-for-our-own-use.md)).

#### REQ-001-URS-NF003: Nothing about the sites of its users

**Description**: The repository and the image SHALL hold no detail of a site that uses the image: no hostnames, companies, master data, deployment details or secrets.

**Related User Stories**: REQ-001-P2-2 | **Rationale**: The repository and the image are public.

#### REQ-001-URS-NF004: Build duration

**Description**: A build SHOULD finish within 30 minutes on a GitHub-hosted runner.

**Related User Stories**: REQ-001-P2-1 | **Rationale**: A bench change waits on two builds (pull request and main line).

## PRS — Functional

#### REQ-001-PRS-F001: Exact pins

**Description**: The pipeline SHALL reject:
- an app pinned to anything other than a `vX.Y.Z` tag or a full commit SHA;
- an app list that doesn't start with ERPNext or lists an app twice;
- an ERPNext pin that is not a `vX.Y.Z` tag;
- a framework or base image version that is not an exact `vX.Y.Z` tag;
- a base image without a sha256 digest;
- Frappe and ERPNext of different major versions;
- an app on a release tag of another major version than Frappe's, unless the app has a version line of its own.

**Related URS**: REQ-001-URS-F001

**Definition of Done**:
- Each violation fails with a message naming the entry.
- Verification: test (`tests/scripts.sh`, one case per violation).
- Evidence: `scripts/check-pins.sh` output; `tests/scripts.sh` output in the check job.

#### REQ-001-PRS-F002: Tag from the inputs

**Description**: The tag SHALL be the ERPNext version followed by the first 16 hex characters of a sha256 over the inputs, so that any change to an input changes the tag and a change to anything else doesn't.

**Related URS**: REQ-001-URS-F002

**Definition of Done**:
- Changing an app pin changes the tag.
- Changing a `build.env` setting changes the tag.
- Changing a non-comment line or parser directive of the `Containerfile` changes the tag.
- Changing a non-comment line of `scripts/build.sh` changes the tag.
- Changing a file in `resources/` changes the tag.
- Changing a comment doesn't change the tag.
- Changing a doc doesn't change the tag.
- Changing a check doesn't change the tag.
- Changing a workflow doesn't change the tag.
- Verification: test (`tests/scripts.sh`).
- Evidence: `tests/scripts.sh` output in the check job.

#### REQ-001-PRS-F003: Published tags are never replaced

**Description**: The pipeline:
- SHALL build a tag only when it isn't published;
- SHALL check again right before the push that the tag doesn't exist;
- SHALL stop when the registry can't be queried.

**Related URS**: REQ-001-URS-F002

**Definition of Done**:
- A tag that exists never leads to a push.
- A lookup that fails never leads to a push.
- Verification: test (`tests/scripts.sh`: lookup of an existing tag, a missing tag and a failing registry) and inspection of a main-line run for a published tag.
- Evidence: `tests/scripts.sh` output; run logs.

#### REQ-001-PRS-F004: Pre-publication smoke test

**Description**:
- **Checks**: Before publishing, the pipeline SHALL run the built image and check:
  - every app is installed, importable and at its pinned version;
  - `sites/apps.txt` lists frappe and the apps of `apps.json` in their order;
  - the framework's requirements hold (REQ-001-PRS-NF001), and so do those of every other installed package;
  - the user has uid 1000;
  - the bench, `sites/`, `sites/apps.txt` and frappe's app belong to group 0 with the owner's rights;
  - the baked assets, `env/bin/gunicorn`, `apps/frappe/socketio.js` with its Node packages, the entrypoint and start scripts exist;
  - no frontend inside an app keeps its `node_modules`, nor an app's own `node_modules` esbuild, typescript or lucide-static;
  - `bench`, `node`, `nginx-entrypoint.sh`, `wait-for-it`, `jq`, `mariadb` and `gs` are on the PATH;
  - frappe/base's Chromium headless shell runs;
  - a PDF/A-3 conversion succeeds (REQ-001-PRS-F007).
- **Failure**: A failed check SHALL stop the run before the push.

**Related URS**: REQ-001-URS-F003

**Definition of Done**:
- Checks: The smoke test prints one line per check.
- Checks, Failure: The smoke test exits non-zero on any failure.
- Verification: test (against the built image, and against it with an app removed from `sites/apps.txt`, which must fail).
- Evidence: smoke-test output in the build log.
- A pull request that changes the smoke or site test but not the inputs runs them on the published image.

#### REQ-001-PRS-F005: Publication rules

**Description**:
- **Push**: The pipeline SHALL push a main tag only from the main line, a pull-request tag only for a pull request whose branch is in the repository, and nothing for a pull request from a fork or a manual run on another branch.
- **Build**: A pull request whose inputs the main line has published SHALL build nothing.

**Related URS**: REQ-001-URS-F004

**Definition of Done**:
- Push: A main-line run for new inputs pushes `<tag>`.
- Push: A pull request from a branch pushes `pr-<tag>`.
- Push: A fork's pull request builds and tests without pushing.
- Push: A manual run on a branch builds and tests without pushing.
- Build: A pull request that changes only docs builds nothing.
- Verification: inspection of one run of each kind.
- Evidence: GitHub Actions run logs.

#### REQ-001-PRS-F006: Weekly update report

**Description**:
- **List**: A scheduled job SHALL run weekly and list each pin, including frappe_docker, with its latest release within the same major version, and each base image's pinned digest with its tag's current one, in a single issue, which it updates or closes.
- **Result**: A base image whose tag has a new digest is due. The job SHALL fail when an update is due (REQ-001-URS-F005) or a lookup failed, and pass otherwise.

**Related URS**: REQ-001-URS-F005

**Definition of Done**:
- Result: An outdated app pin fails the job.
- List, Result: An ERPNext pin younger than 30 days with a newer release passes and is listed.
- Result: An ERPNext pin older than 30 days fails.
- Result: A base image re-pushed under its tag fails.
- Result: Blocked network access fails.
- Verification: test (`tests/scripts.sh`, with stubbed lookups).
- Evidence: `tests/scripts.sh` output; the issue on GitHub.

#### REQ-001-PRS-F014: Bump pull request

**Description**:
- **Bump**: When an update is due, the weekly job SHALL open or refresh one pull request from a fixed branch that bumps each due app to its latest release within the major version and a due ERPNext together with the Frappe release its official image was built with, the base images of that Frappe release by digest and `BENCH_BUILD` 1, with the README's table; and SHALL start the build and tests on it. It SHALL NOT bump ERPNext when that Frappe release can't be found.
- **By hand**: Where the weekly job may not open the pull request, the update issue SHALL link it for opening by hand.
- **Others' commits**: The weekly job SHALL NOT overwrite a commit on the fixed branch that it didn't make.

**Related URS**: REQ-001-URS-F005

**Definition of Done**:
- Bump: The bumped inputs pass `scripts/check-pins.sh`.
- Bump: An ERPNext without a known Frappe release stays and is named in the report.
- Bump: Nothing due changes nothing.
- Verification: test (`tests/scripts.sh`, with stubbed registries) and inspection of one pull request.
- Evidence: `tests/scripts.sh` output; the pull request.

#### REQ-001-PRS-F007: PDF/A conversion available

**Description**: The image SHALL include Ghostscript on the `PATH`, so a PDF converts to PDF/A-3 the way haflinger_saddle converts it: SAFER, in a folder with the print and the app's own `pdfa/pdfa.ps` and `pdfa/sRGB2014.icc`.

**Related URS**: REQ-001-URS-F006

**Definition of Done**:
- The smoke test finds the app's two files.
- The smoke test converts a PDF that way and finds the PDF/A-3 identification and the output intent.
- Verification: test.
- Evidence: smoke-test output.

#### REQ-001-PRS-F008: Attestations

**Description**: Every published tag SHALL have a signed provenance attestation and a signed CycloneDX SBOM attestation, stored in the registry with the image.

**Related URS**: REQ-001-URS-F007

**Definition of Done**:
- `gh attestation verify oci://ghcr.io/interlusion/erpnext-zoo:<tag> --repo Interlusion/erpnext-zoo --source-ref refs/heads/main` succeeds for a main tag, with and without `--predicate-type https://cyclonedx.org/bom`.
- Verification: test, run by the pipeline on every pushed digest right after signing.
- Evidence: the attest job's log.

#### REQ-001-PRS-F009: Vulnerability scan

**Description**:
- **Scan**: Every build SHALL scan the image for known vulnerabilities, and a weekly job SHALL scan the main line's published image again.
- **Results**: The results SHALL go to the repository's code scanning without failing the run.

**Related URS**: REQ-001-URS-F008

**Definition of Done**:
- Scan, Results: Code scanning shows the scanner's results for the main line, dated by the last build or weekly scan.
- Verification: inspection.
- Evidence: the repository's code scanning page; the Build and Scan run logs.

#### REQ-001-PRS-F010: Versions in the README

**Description**:
- **Table**: The README SHALL list the main line's exact versions of Frappe, every app, the base images and frappe_docker.
- **Check**: The pipeline SHALL fail when the README's versions differ from the inputs.

**Related URS**: REQ-001-URS-F001

**Definition of Done**:
- Table, Check: A README version that differs from `apps.json` or `build.env` fails the check.
- Table, Check: An app missing from the table fails the check.
- Verification: test.
- Evidence: `scripts/check-pins.sh` output.

#### REQ-001-PRS-F011: Pull-request tags expire

**Description**:
- **Delete**: A monthly job SHALL delete pull-request tags older than 30 days together with their attestations.
- **Keep**: The monthly job SHALL NOT delete a main tag or anything a kept tag refers to.
- **Failure**: A failed lookup SHALL stop the job before the first deletion.

**Related URS**: REQ-001-URS-F004

**Definition of Done**:
- Delete: An old `pr-` image, its `sha256-<digest>` referrers index and the attestations it lists are deleted.
- Delete, Keep: A younger `pr-` image stays.
- Keep: A version with a main tag stays.
- Keep: Attestations a kept index lists stay.
- Failure: A failed manifest lookup deletes nothing.
- Verification: test (`tests/scripts.sh`, with a stubbed packages API) and inspection of one scheduled run.
- Evidence: `tests/scripts.sh` output; the Cleanup run log.

#### REQ-001-PRS-F012: Releases

**Description**:
- **Release**: The pipeline SHALL create a GitHub release for every published main tag, named like it, on the commit the image was built from. Every main-line run SHALL create the release of the tag of its current inputs if that tag has none, also when the run built nothing.
- **Notes**: The release SHALL have notes generated from the inputs:
  - the image reference with digest,
  - the attestation check,
  - the versions changed since the previous release with a link to the steps for moving a site,
  - and the merged pull requests.
- **Limits**: The pipeline SHALL create no release for a `pr-` tag or for an image whose attestations (REQ-001-PRS-F008) don't verify, leave an existing release unchanged, and mark only the release of the main line's current inputs as the latest.

**Related URS**: REQ-001-URS-F009

**Definition of Done**:
- Release: A main run that publishes a tag creates its release.
- Release, Limits: A later main run with the same inputs creates the release if it is missing and changes nothing otherwise.
- Limits: A pull request creates no release.
- Notes: The notes list exactly the pins that differ between the two releases' commits.
- Verification: test (`tests/scripts.sh`: `scripts/release.sh` with a stubbed registry and `gh`) and inspection of one release.
- Evidence: `tests/scripts.sh` output; the Releases page.

#### REQ-001-PRS-F013: Pre-publication site test

**Description**:
- **Stack**: Before publishing, the pipeline SHALL run the built image as frappe_docker's deployment does (MariaDB, Redis, backend, websocket, worker, nginx).
- **Site**: Before publishing, the pipeline SHALL:
  - create a site with the apps of `sites/apps.txt` in their order;
  - create a site with the last main tag published before the change, in the order of main's history, and move it to the built image (the apps the built image drops uninstalled with the previous image first, as the guide describes, then its `sites/apps.txt`, `bench migrate`, the apps it adds installed);
  - migrate the site;
  - back it up with its files and restore it.
- **Checks**: Before publishing, the pipeline SHALL check on the site that:
  - the installed apps are those of `sites/apps.txt` in their order (apps a move installed afterwards last);
  - no custom field links to a missing DocType;
  - a document prints as PDF with the site's default generator and the image's Chromium (`chromium_path`, as frappe_docker's configurator sets it) without Frappe downloading one;
  - a Website Theme compiles against Bootstrap;
  - a background job runs;
  - every app's realtime handlers load;
  - nginx serves a page, the API, a bundle of each app with assets, every library under `node_modules` the bundles name (and the directories they name exist), the icons and logos the apps' hooks name, and the Socket.IO handshake.
- **E-invoice**: Before publishing, the pipeline SHALL check on the site that:
  - a German company's sales invoice, submitted with the profile EN 16931, gets a ZUGFeRD PDF that prints the invoice and holds its XML;
  - the XML passes the official rules and one with a wrong total doesn't;
  - this PDF, uploaded through nginx as a received e-invoice, is read and checked by the worker.
- **Failure**: A failed step SHALL stop the run before the push.

**Related URS**: REQ-001-URS-F003

**Definition of Done**:
- Checks, E-invoice: `scripts/site-test.sh` prints one line per check.
- `scripts/site-test.sh` prints the services' logs on failure.
- Stack, Site, Checks, E-invoice, Failure: `scripts/site-test.sh` exits non-zero on any failure.
- Verification: test.
- Evidence: site-test output in the build log.

## PRS — Non-Functional

#### REQ-001-PRS-NF001: Framework requirements hold

**Description**:
- **Cap**: The build SHALL cap an app's dependency where its range would move a framework requirement, each cap listed in the `Containerfile` header.
- **Check**: The smoke test SHALL check every requirement the framework declares for the image's platform.

**Related URS**: REQ-001-URS-NF001

**Definition of Done**:
- Cap, Check: Every Frappe requirement is installed in a version its specifier allows.
- Verification: test.
- Evidence: the "Frappe's requirements satisfied" line of the smoke test.

#### REQ-001-PRS-NF002: amd64 image

**Description**: The pipeline SHALL build and publish a linux/amd64 image.

**Related URS**: REQ-001-URS-NF002

**Definition of Done**:
- The published image's platform is linux/amd64.
- Verification: inspection (`docker buildx imagetools inspect`).
- Evidence: registry metadata.

#### REQ-001-PRS-NF003: No site details

**Description**:
- **Scanning**: Secret scanning with push protection SHALL be on for the repository.
- **Review**: Changes SHALL be reviewed for site details before they are merged.

**Related URS**: REQ-001-URS-NF003

**Definition of Done**:
- Scanning: The repository's security settings show secret scanning and push protection on.
- Review: A search of the repository for the hostnames and company names of its known users finds nothing.
- Verification: inspection.
- Evidence: the settings page; the search output in the pull request.

## Acceptance Criteria Summary

- `scripts/check-pins.sh` rejects every kind of loose pin and a README table that differs from the inputs.
- The tag changes with every input and with nothing else.
- No run pushes a tag that exists or that it couldn't look up; forks never push.
- The smoke test fails on a missing app, a wrong version, a broken requirement of Frappe or another package, a missing tool or a failed PDF/A-3 conversion.
- No image is published whose site can't be created, migrated from the previous main tag, printed from or served.
- Every published tag verifies with `gh attestation verify`, for provenance and SBOM.
- Code scanning shows current findings for the main line.
- The weekly report lists every newer release and fails only when an update is due or a lookup failed; what is due arrives as one pull request.
- Pull-request tags older than 30 days are deleted with their attestations; main tags never.
- Every main tag has a release with generated notes; `pr-` tags have none.

## Assumptions

- GitHub keeps code scanning, artifact attestations and unlimited standard-runner minutes free for public repositories.
- The SBOM of an image stays under the attestation limit of 16 MB.
- frappe_docker keeps publishing `frappe/base` and `frappe/build` per Frappe release.

## Open Questions

None.


# Bench Image — Requirement Specification

| Meta | Value |
|:-----|:------|
| **Status** | Baselined |
| **Version** | 0.3 |
| **Date** | 2026-12-22 |
| **Next case key** | D150 |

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

- **Inputs**: the files that determine the image's content: `apps.json`, the settings in `build.env`, the `Containerfile` (without comments, with its parser directives), `scripts/build.sh` (without comments), `resources/` and the notices in `LICENSES/saxonche/`, both with their comments (canonical list: `scripts/bench-hash.sh`). Workflows, checks and docs are not inputs.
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

**Description**: The pipeline SHALL reject, with a message naming the entry:
- an app pinned to anything other than a `vX.Y.Z` tag or a full commit SHA;
- an app list that doesn't start with ERPNext or lists an app twice, also when the two differ in case;
- an ERPNext pin that is not a `vX.Y.Z` tag;
- a framework or base image version that is not an exact `vX.Y.Z` tag;
- a base image without a sha256 digest;
- Frappe and ERPNext of different major versions;
- an app on a release tag of another major version than Frappe's, unless the app has a version line of its own.

**Related URS**: REQ-001-URS-F001

**Definition of Done**:
- D001 An app pinned to a branch: rejected, the message naming the pin.
- D002 An app pinned to a shortened commit SHA: rejected, the message naming the pin.
- D003 An app pinned to a full commit SHA: accepted.
- D004 An app list that starts with another app: rejected, the message naming the app it must start with.
- D005 An app listed twice, once in capitals: rejected, the message naming the app.
- D006 ERPNext pinned to a full commit SHA: rejected, the message naming ERPNext.
- D007 A framework version that is a branch: rejected, the message naming the setting.
- D008 A version of `frappe/base`, or of `frappe/build`, that is a branch: rejected, the message naming the setting.
- D009 `frappe/base`, or `frappe/build`, without a sha256 digest: rejected, the message naming the setting.
- D010 Frappe 15 with ERPNext 16: rejected, the message naming both versions.
- D011 An app on a release tag of another major version than Frappe's: rejected, the message naming the app.
- D012 An app with a version line of its own on another major version: accepted.
- Verification: test

#### REQ-001-PRS-F002: Tag from the inputs

**Description**: The tag SHALL be the ERPNext version followed by a hyphen and the first 16 hex characters of a sha256 over the inputs, so that any change to an input changes the tag and a change to anything else doesn't.

**Related URS**: REQ-001-URS-F002

**Definition of Done**:
- D013 The tag is the ERPNext version without its `v`, a hyphen and 16 hex characters.
- D014 Changing an app pin changes the tag.
- D015 Changing a `build.env` setting changes the tag.
- D016 Changing a line of the `Containerfile` that is no comment changes the tag.
- D017 Changing a parser directive of the `Containerfile` changes the tag.
- D018 Changing a line of `scripts/build.sh` that is no comment changes the tag.
- D019 Changing a file in `resources/`, be it a comment, changes the tag.
- D020 Changing a file in `LICENSES/saxonche/` changes the tag; changing another licence file doesn't.
- D021 Changing a comment in the `Containerfile`, in `scripts/build.sh` or in `build.env` doesn't change the tag.
- D022 Changing a doc doesn't change the tag.
- D023 Changing a check doesn't change the tag.
- D024 Changing a workflow doesn't change the tag.
- Verification: test

#### REQ-001-PRS-F003: Published tags are never replaced

**Description**:
- **Build**: The pipeline SHALL build a tag only when it isn't published. A manual run on another branch than the main line MAY build a published tag again, as it never pushes (REQ-001-PRS-F005).
- **Before the push**: The pipeline SHALL check again right before the push that the tag doesn't exist, and SHALL NOT push when it does or when that check fails.
- **Registry**: The pipeline SHALL stop when the registry can't be queried.

**Related URS**: REQ-001-URS-F002

**Definition of Done**:
- D025 Build: A main-line run for a published tag builds and pushes nothing.
- D026 Build: A pull request whose pull-request tag is published builds and pushes nothing.
- D027 Before the push: A tag published since the run began isn't pushed, and the run fails.
- D028 Before the push: A failed lookup right before the push pushes nothing, and the run fails.
- D029 Registry: A failed lookup at the start of a run fails it before it builds.
- D030 Registry: A failed lookup is never reported as a missing tag.
- Verification: test

#### REQ-001-PRS-F004: Pre-publication smoke test

**Description**:
- **Checks**: Before publishing, the pipeline SHALL run the built image and check:
  - every app is installed and importable, and at its pinned version where the pin is a release tag;
  - `sites/apps.txt` lists frappe and the apps of `apps.json` in their order;
  - the framework's requirements hold (REQ-001-PRS-NF001), and so do those of every other installed package (without the extras a requirement names);
  - importing the apps and Haflinger doesn't load saxonche, and the image carries the notices compiled for the version of saxonche it holds ([ADR-006](../arc42/adr/ADR-006-saxonche-in-the-image.md));
  - the user has uid 1000;
  - the bench, `sites/`, `sites/apps.txt` and frappe's app belong to group 0 with the owner's rights;
  - the baked assets, outside `sites/`, `env/bin/gunicorn`, `apps/frappe/socketio.js` with its Node packages, the entrypoint and start scripts exist;
  - no frontend inside an app keeps its `node_modules`, nor an app's own `node_modules` esbuild, typescript or lucide-static;
  - `bench`, `node`, `nginx-entrypoint.sh`, `wait-for-it`, `jq`, `mariadb` and `gs` are on the PATH;
  - frappe/base's Chromium headless shell runs;
  - a PDF/A-3 conversion succeeds (REQ-001-PRS-F007).
- **Output**: The smoke test SHALL print one line per check, a failed one's starting with `FAIL`.
- **Failure**: A failed check SHALL stop the run before the push.
- **Changed tests**: A pull request that changes the smoke test or the site test (REQ-001-PRS-F013) but not the inputs SHALL run both on the published image.

**Related URS**: REQ-001-URS-F003

**Definition of Done**:
- D031 Checks: Every app imports, and has the version of its release tag.
- D032 Checks: `sites/apps.txt` lists frappe, then the apps of `apps.json` in their order.
- D033 Checks: Every requirement of every installed package other than the framework is installed in a version it allows.
- D034 Checks: saxonche isn't loaded once every app and Haflinger are imported.
- D035 Checks: The notices name the version of saxonche that is installed.
- D036 Checks: The user has uid 1000.
- D037 Checks: The bench, `sites/`, `sites/apps.txt`, frappe's app and a file in it belong to group 0, with the owner's rights.
- D038 Checks: The baked assets of frappe are in the bench's `assets/`, and `sites/assets` doesn't exist.
- D039 Checks: `env/bin/gunicorn`, `apps/frappe/socketio.js` and its package `socket.io` exist, and the entrypoint and start scripts are executable.
- D040 Checks: No frontend inside an app has a `node_modules`.
- D041 Checks: No app's own `node_modules` holds esbuild, typescript or lucide-static, at any depth.
- D042 Checks: `bench`, `node`, `nginx-entrypoint.sh`, `wait-for-it`, `jq`, `mariadb` and `gs` are each on the PATH.
- D043 Checks: frappe/base's Chromium headless shell prints its version.
- D044 Checks, Output, Failure: The built image with its last app taken out of `sites/apps.txt` fails the smoke test, with a line that starts with `FAIL`.
- D148 Output: A log of the smoke test has one line per check. (inspection)
- D045 Failure: The push comes after the smoke test in the same job, which ends at the first failure. (inspection)
- D046 Changed tests: A pull request that changes the smoke test, the site test, or the site test's database or Redis, but not the inputs, runs the tests on main's image of its inputs, or else on its pull-request image, and builds and pushes nothing.
- D047 Changed tests: A pull request that changes docs, or the image of a linter, runs neither test.
- Verification: test and inspection

#### REQ-001-PRS-F005: Publication rules

**Description**:
- **Push**: The pipeline SHALL push a main tag only from the main line, a pull-request tag only for a pull request whose branch is in the repository, and nothing for a pull request from a fork or a manual run on another branch; it SHALL build and test these too.
- **Build**: A pull request whose inputs the main line has published SHALL build and push nothing.

**Related URS**: REQ-001-URS-F004

**Definition of Done**:
- D048 Push: A main-line run for new inputs, also one started by hand, builds, tests and pushes `<tag>`.
- D049 Push: A pull request from a branch, with new inputs, builds, tests and pushes `pr-<tag>`.
- D050 Push: A fork's pull request with new inputs builds and tests without pushing.
- D051 Push: A manual run on another branch builds and tests without pushing.
- D052 Build: A pull request that changes only docs builds and pushes nothing.
- Verification: test

#### REQ-001-PRS-F006: Weekly update report

**Description**:
- **List**: A scheduled job SHALL run weekly and list each pin, including frappe_docker, with its latest release within the same major version, and each base image's pinned digest with its tag's current one. An app pinned to a commit SHALL be listed for checking by hand.
- **Issue**: The job SHALL keep the list in a single issue while a newer release exists, opened or updated by each run without a failed lookup, and SHALL close it when everything is current.
- **Result**: The job SHALL fail when an update is due (REQ-001-URS-F005) or a lookup failed, and pass otherwise. A base image whose tag has a new digest is due too.

**Related URS**: REQ-001-URS-F005

**Definition of Done**:
- D053 List: The job is scheduled once a week. (inspection)
- D054 List: The list has Frappe, every app of `apps.json`, `frappe/base`, `frappe/build` and frappe_docker, each with its pin and its latest release.
- D146 List: An app pinned to a commit is listed for checking by hand, and isn't due.
- D055 List: The list has the pinned digest of `frappe/base` and of `frappe/build`, each with its tag's current one.
- D056 List, Result: A release of the next major version isn't listed as an update, and the job passes.
- D057 Issue: A newer release, no issue open: one is opened.
- D058 Issue: A newer release, the issue open: it is updated, and no second one opened.
- D059 Issue: Everything current, the issue open: it is closed.
- D060 List, Result: An app with a newer release: marked due, and the job fails.
- D061 List, Result: An ERPNext pin of 30 days with a newer release: listed as an update with its age, and the job passes.
- D062 Result: An ERPNext pin of 31 days with a newer release: the job fails.
- D063 List, Result: A base image pushed again under its tag: marked due, and the job fails.
- D064 Result: A failed lookup of a release, of a base image's digest, or of the ERPNext pin's age: the job fails, and the update isn't called due.
- Verification: test and inspection

#### REQ-001-PRS-F014: Bump pull request

**Description**:
- **Bump**: When an update is due and no lookup failed, the weekly job SHALL open or refresh one pull request from a fixed branch, and SHALL start the build and tests on it. The pull request SHALL bump, with the README's table:
  - each due app to its latest release within the major version;
  - a due ERPNext to its latest release within the major version, together with the Frappe release its official image was built with, the base images of that Frappe release by digest and `BENCH_BUILD` 1;
  - a base image that was pushed again to its tag's current digest.
- **Unknown Frappe**: The job SHALL NOT bump ERPNext when that Frappe release can't be found, and SHALL say so in the list.
- **By hand**: Where the organisation doesn't let the job open pull requests, the update issue SHALL link a page that opens it from the branch.
- **Others' commits**: The job SHALL NOT overwrite a commit on that branch that it didn't make.

**Related URS**: REQ-001-URS-F005

**Definition of Done**:
- D065 Bump: A due app is pinned to its latest release within the major version.
- D066 Bump: A due ERPNext is pinned to its latest release, Frappe and both base images to the Frappe release its official image was built with, the base images with new digests, and `BENCH_BUILD` is 1.
- D067 Bump: A base image pushed again keeps its tag and gets the current digest.
- D068 Bump: The bumped inputs pass the checks of REQ-001-PRS-F001 and REQ-001-PRS-F010, also with an app whose repository's name differs from its own by a hyphen.
- D069 Bump: Nothing due changes nothing.
- D070 Bump: No pull request open: one is opened from the fixed branch, which changes only the pins and the README, and the build is started on it.
- D071 Bump: The pull request open: the branch and the pull request's text are refreshed, and no second one opened.
- D072 Unknown Frappe: ERPNext keeps its pin, the list says why, and the other due bumps are made.
- D073 By hand: A pull request that can't be opened: the issue links the page that opens it from the branch.
- D074 Others' commits: A commit by someone else on the branch: nothing is pushed, and no pull request opened or changed.
- Verification: test

#### REQ-001-PRS-F007: PDF/A conversion available

**Description**: The image SHALL include Ghostscript on the `PATH`, so a PDF converts to PDF/A-3 the way haflinger_saddle converts it: SAFER, in a folder with the print and the app's own `pdfa/pdfa.ps` and `pdfa/sRGB2014.icc`.

**Related URS**: REQ-001-URS-F006

**Definition of Done**:
- D075 A PDF converted in the image that way, with the app's two files, has the PDF/A-3 identification and an output intent.
- Verification: test

#### REQ-001-PRS-F008: Attestations

**Description**: Every published tag SHALL have a signed provenance attestation and a signed CycloneDX SBOM attestation, stored in the registry with the image. A user can check a main tag's with `gh attestation verify oci://ghcr.io/interlusion/erpnext-zoo:<tag> --repo Interlusion/erpnext-zoo --source-ref refs/heads/main`, and the SBOM's with `--predicate-type https://cyclonedx.org/bom` besides.

**Related URS**: REQ-001-URS-F007

**Definition of Done**:
- D076 That command, with the git ref of the run, verifies the provenance of every pushed digest right after signing.
- D077 That command, with the git ref of the run and the SBOM's predicate type, verifies the SBOM of every pushed digest right after signing.
- D078 The registry lists both attestations as referrers of a published image. (inspection)
- Verification: test and inspection

#### REQ-001-PRS-F009: Vulnerability scan

**Description**:
- **Scan**: Every build SHALL scan the image for known vulnerabilities, and a weekly job SHALL scan the main line's published image again.
- **Results**: The results of a build that publishes and of the weekly job SHALL go to the repository's code scanning; the high and critical ones of every build SHALL be in its log, of a long table the end. Findings SHALL NOT fail the run.
- **Fixes**: The weekly job SHALL list the packages with a high or critical vulnerability that has a fix, those with a critical one first, each with where it comes from, and SHALL count those a rebuild can update. It SHALL fail when the scan has no results to list from.

**Related URS**: REQ-001-URS-F008

**Definition of Done**:
- D079 Scan, Results: Code scanning shows the results of the last build that published. (inspection)
- D080 Scan, Results: Code scanning shows the results of the last weekly job, dated by it. (inspection)
- D147 Results: The log of a build, one that doesn't publish included, shows the end of its table of high and critical vulnerabilities. (inspection)
- D081 Results: A build and a weekly job with findings pass. (inspection)
- D082 Fixes: A Debian package, a Python package, an app's Node package, one of `frappe/base`'s npm and a program in Go are each listed with where they come from, the copies of a package in one row.
- D083 Fixes: A package with a critical vulnerability is listed first.
- D084 Fixes: A vulnerability without a fix, or below high, isn't listed.
- D085 Fixes: The list says how many packages there are and how many of them a rebuild can update.
- D086 Fixes: A scan that found nothing: the list says none.
- D087 Fixes: A scan report without results: the job fails.
- Verification: test and inspection

#### REQ-001-PRS-F010: Versions in the README

**Description**: The README SHALL list the main line's exact versions of Frappe, every app, the base images and frappe_docker, and the pipeline SHALL fail when they differ from the inputs.

**Related URS**: REQ-001-URS-F001

**Definition of Done**:
- D088 An app's version in the README that differs from its pin fails the check, the message naming the app.
- D089 Frappe's version in the README that differs from its pin fails the check.
- D090 A base image's version in the README that differs from its pin fails the check.
- D091 frappe_docker's version in the README that differs from the `Containerfile`'s fails the check.
- D092 An app missing from the README's table fails the check, the message naming the app.
- D093 An app in the README's table that `apps.json` doesn't list fails the check.
- Verification: test

#### REQ-001-PRS-F011: Pull-request tags expire

**Description**:
- **Delete**: A monthly job SHALL delete pull-request tags older than 30 days together with their attestations.
- **Keep**: The job SHALL NOT delete a main tag or anything a kept tag refers to. An image with a pull-request tag and another tag is kept, with a warning.
- **Failure**: A failed lookup SHALL stop the job before the first deletion.

**Related URS**: REQ-001-URS-F004

**Definition of Done**:
- D094 Delete: The job is scheduled once a month. (inspection)
- D095 Delete: A `pr-` image of 31 days, its `sha256-<digest>` referrers index and the attestations only that index lists are deleted.
- D096 Keep: A `pr-` image of 29 days stays.
- D097 Keep: A main tag stays, however old, and so does an image with a main tag and a `pr-` tag, with a warning.
- D098 Keep: An attestation that a kept index lists too stays.
- D099 Failure: A failed lookup of the package's versions deletes nothing, and the job fails.
- D100 Failure: A failed lookup of a manifest deletes nothing, and the job fails.
- Verification: test and inspection

#### REQ-001-PRS-F012: Releases

**Description**:
- **Release**: The pipeline SHALL create a GitHub release for every published main tag, named like it, on the commit the image was built from. Every main-line run SHALL create the release of the tag of its current inputs if that tag has none, also when the run built nothing.
- **Notes**: The release's notes SHALL hold:
  - the image reference with digest;
  - the attestation check;
  - the versions changed since the previous release, a base image pushed again among them;
  - for an app that is new, that `bench migrate` doesn't install it, and for one that is removed, that it is uninstalled first;
  - a link to the steps for moving a site;
  - the merged pull requests.
- **Limits**: The pipeline SHALL create no release for a `pr-` tag, for an image whose attestations (REQ-001-PRS-F008) don't verify, or for one built from a commit outside the main line's history; SHALL leave an existing release unchanged; and SHALL mark only the release of the main line's current inputs as the latest.

**Related URS**: REQ-001-URS-F009

**Definition of Done**:
- D101 Release: A published main tag without a release gets one, named like it, on the commit the image was built from.
- D102 Release: A main-line run that built nothing goes on to the release. (inspection)
- D103 Notes: The notes name the image with its digest, and the attestation check.
- D104 Notes: The notes list exactly the pins that differ between the two releases' commits: a changed app, `BENCH_BUILD`, a new digest under the same tag and an added app, and no unchanged pin.
- D105 Notes: An added app is named as new, not installed by `bench migrate`.
- D106 Notes: A removed app is named as removed, to be uninstalled from each site with the old image first.
- D107 Notes: The notes link the guide's section on moving a site, which exists.
- D108 Notes: The notes hold the pull requests merged since the previous release.
- D109 Limits: A `pr-` tag gets no release.
- D110 Limits: A pull request's run doesn't start the release. (inspection)
- D111 Limits: An image whose provenance, or whose SBOM, doesn't verify gets no release, and the run fails.
- D112 Limits: An image built from a commit outside the history gets no release, and the run fails.
- D113 Limits: A tag that has a release: nothing is created or changed.
- D114 Limits: The release of the current inputs is marked as the latest; one of earlier inputs isn't.
- Verification: test and inspection

#### REQ-001-PRS-F013: Pre-publication site test

**Description**:
- **Stack**: Before publishing, the pipeline SHALL run the built image as frappe_docker's deployment does (MariaDB, Redis, backend, websocket, worker, nginx).
- **Sites**: The pipeline SHALL test two sites on it:
  - a new one, created with the apps of `sites/apps.txt` in their order;
  - a moved one, created with the last main tag published before the change, in the order of main's history, and moved to the built image: the apps the built image drops uninstalled with the previous image first, as the guide describes, then its `sites/apps.txt`, `bench migrate`, the apps it adds installed. Without such a tag there is no moved site.
- **Steps**: The pipeline SHALL migrate each site, back it up with its files and restore it, and then make the checks below on it.
- **Checks**: The pipeline SHALL check that:
  - the installed apps are those of `sites/apps.txt` in their order (apps a move installed afterwards last);
  - no custom field links to a missing DocType;
  - a document prints as PDF with the site's default generator, whichever Frappe set;
  - a document prints as PDF with Chrome, which ERPNext's print formats name, from the image's Chromium (`chromium_path`, as frappe_docker's configurator sets it), without Frappe downloading one;
  - a Website Theme compiles against Bootstrap;
  - a background job runs;
  - every app's realtime handlers load;
  - nginx serves a page, the API, a bundle of each app with assets, every script and stylesheet under `node_modules` the bundles name (and the directories they name exist), the desk's icons and the logos of the apps screen that the apps' hooks name, and the Socket.IO handshake.
- **E-invoice**: The pipeline SHALL check that:
  - a German company's sales invoice, submitted with the profile EN 16931, gets a ZUGFeRD PDF that prints the invoice and holds its XML;
  - the XML passes the official rules and one with a wrong total doesn't;
  - this PDF, uploaded through nginx as a received e-invoice, is read and checked by the worker.
- **Output**: The site test SHALL print one line per check, and the services' logs when a step failed.
- **Failure**: A failed step SHALL stop the run before the push, and so SHALL a failed lookup of the previous tag.

**Related URS**: REQ-001-URS-F003

**Definition of Done**:
- D115 Stack, Sites: A new site with the image's apps is created on the running services.
- D116 Sites: A site created with the previous main tag loses the dropped apps, is migrated on the built image and gets the added ones.
- D117 Sites: The previous tag is that of the last commit on main's first-parent history whose tag is published, not the last by version.
- D118 Sites: A commit whose tag wasn't published is passed over.
- D119 Sites: A change that keeps the tag starts from the tag before it, not from its own.
- D120 Sites: No other published main tag in the history: none is named.
- D121 Steps: `bench migrate`, a backup with files and its restore succeed on each site, before the checks.
- D122 Checks: The installed apps are those of `sites/apps.txt` in their order, those a move installed afterwards last.
- D123 Checks: Every custom field of a type that links names a DocType that exists.
- D124 Checks: A document prints as PDF with the site's default generator, and Frappe doesn't fall back to another because the image lacks it.
- D149 Checks: A document prints as PDF with Chrome, and the bench holds no downloaded Chromium afterwards.
- D125 Checks: A Website Theme that uses a variable of Bootstrap compiles, and nginx serves its rules.
- D126 Checks: A job on the short queue finishes.
- D127 Checks: Each app's realtime handlers load in Node.js.
- D128 Checks: nginx serves the login page, and the API answers a ping.
- D129 Checks: Every bundle the assets' manifest names exists, and nginx serves one of each app that has any.
- D130 Checks: nginx serves every script and stylesheet under `node_modules` the bundles name, and the directories they name exist; finding none fails.
- D131 Checks: nginx serves every icon of the desk and every logo of the apps screen that the apps' hooks name; finding none fails.
- D132 Checks: The Socket.IO handshake succeeds through nginx.
- D133 E-invoice: A German company's sales invoice with the profile EN 16931 is submitted and gets a PDF.
- D134 E-invoice: The PDF prints the invoice's number, customer and total, and its XML names the same number and customer.
- D135 E-invoice: The XML passes the official rules.
- D136 E-invoice: The XML with a wrong total fails the official rules.
- D137 E-invoice: The PDF, uploaded through nginx as a received e-invoice, is read by the worker with the invoice's number and no blocking finding.
- D138 Output: A log of the site test has one line per check, and that of a failed one the services' logs. (inspection)
- D139 Failure: The push comes after both sites' tests in the same job, which ends at the first failure. (inspection)
- D140 Failure: A failed registry lookup of the previous tag, or a shallow clone that ends before one is found, fails.
- Verification: test and inspection

## PRS — Non-Functional

#### REQ-001-PRS-NF001: Framework requirements hold

**Description**:
- **Cap**: The build SHALL cap an app's dependency where its range would move a framework requirement, each cap listed in the `Containerfile` header.
- **Check**: The smoke test (REQ-001-PRS-F004) SHALL check every requirement the framework declares for the image's platform.

**Related URS**: REQ-001-URS-NF001

**Definition of Done**:
- D141 Cap, Check: Every requirement Frappe declares for the image's platform is installed in a version its specifier allows.
- D142 Cap: The `Containerfile` header lists every cap the build sets, or there is none. (inspection)
- Verification: test and inspection

#### REQ-001-PRS-NF002: amd64 image

**Description**: The pipeline SHALL build and publish a linux/amd64 image.

**Related URS**: REQ-001-URS-NF002

**Definition of Done**:
- D143 The registry names linux/amd64 as the published image's platform. (inspection)
- Verification: inspection

#### REQ-001-PRS-NF003: No site details

**Description**:
- **Scanning**: Secret scanning with push protection SHALL be on for the repository.
- **Review**: Changes SHALL be reviewed for site details before they are merged.

**Related URS**: REQ-001-URS-NF003

**Definition of Done**:
- D144 Scanning: The repository's security settings show secret scanning and push protection on. (inspection)
- D145 Review: A search of the repository for the hostnames and company names of its known users finds nothing. (inspection)
- Verification: inspection

## Acceptance Criteria Summary

- The pipeline rejects every kind of loose pin and a README table that differs from the inputs.
- The tag changes with every input and with nothing else.
- No run pushes a tag that exists or that it couldn't look up; forks never push.
- The smoke test fails on a missing app, a wrong version, a broken requirement of Frappe or another package, a missing tool, saxonche without its notices or a failed PDF/A-3 conversion.
- No image is published whose site can't be created, migrated from the previous main tag, backed up and restored, printed from or served, or can't make and receive an e-invoice.
- Every published tag verifies with `gh attestation verify`, for provenance and SBOM.
- Code scanning shows current findings for the main line, and the weekly scan lists those with a fix.
- The weekly report lists every newer release and fails only when an update is due or a lookup failed; what is due arrives as one pull request.
- Pull-request tags older than 30 days are deleted with their attestations; main tags never.
- Every main tag has a release with generated notes; `pr-` tags have none.

## Assumptions

- GitHub keeps code scanning, artifact attestations and unlimited standard-runner minutes free for public repositories.
- The SBOM of an image stays under the attestation limit of 16 MB.
- frappe_docker keeps publishing `frappe/base` and `frappe/build` per Frappe release.

## Open Questions

None.


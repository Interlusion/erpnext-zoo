# The container images of the checks, the scans and the site test, pinned by
# tag and digest: the one place they are named. Never built; scripts/tool.sh
# reads the reference of a stage, and Dependabot (docker, /tools) updates
# them. The file is named Dockerfile, not Containerfile, for Dependabot.

FROM rhysd/actionlint:1.7.12@sha256:b1934ee5f1c509618f2508e6eb47ee0d3520686341fec936f3b79331f9315667 AS actionlint
FROM ghcr.io/zizmorcore/zizmor:1.33.1@sha256:ecd3ffe6158de1322e05a044ed43749bee12b1dccb7e1a7859bc6ac4b2a1c516 AS zizmor
FROM koalaman/shellcheck:v0.12.0@sha256:58f379f5dc85dd049c9795f66706745f7cf9c8638f5149f4a5b87c0d42de4149 AS shellcheck
FROM hadolint/hadolint:v2.16.1@sha256:e34c5043282e5d76212d5aff8e0cf002fb9348d6ccf19bd487b4a4675a16ff6d AS hadolint
FROM ghcr.io/astral-sh/ruff:0.17.7@sha256:4f73d03f5f22c169f1f2231c6e57f2122e2cd3d7079d2dcd373dd56ee8601e99 AS ruff
FROM python:3.14.11-slim@sha256:4f5e968fa5626f4e8cd05b669f930d985d25643c98017d71e4a013f42c5debe0 AS python
FROM lycheeverse/lychee:0.24.2@sha256:e2d19e57cf6ab037026f20b8e449a1f30d9d7f81eef4194763aab2eab20bd28d AS lychee
FROM ghcr.io/gitleaks/gitleaks:v8.30.1@sha256:c00b6bd0aeb3071cbcb79009cb16a60dd9e0a7c60e2be9ab65d25e6bc8abbb7f AS gitleaks
FROM aquasec/trivy:0.77.0@sha256:6c905f47039ccead7e05e9c452b9a880e02d5a410d7eb6b70fa71fd9f7f54a36 AS trivy

# Services of the site test (scripts/site-test.compose.yaml), the versions of
# frappe_docker's compose overrides; Dependabot moves only their patch level
# (.github/dependabot.yml).
FROM mariadb:11.8@sha256:f9c8e1499321d4fef75cd16828bfa6e64a108710ab50c27a27e27812f22afc24 AS mariadb
FROM redis:8.6-alpine@sha256:dd0eaba48c66384f2ea89d4df169874363810a8921515d3432fabe71967a4297 AS redis

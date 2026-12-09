# syntax=docker/dockerfile:1
# check=skip=InvalidDefaultArgInFrom
#
# The ERPNext bench image: Frappe and the apps listed in apps.json, baked in at
# build time on frappe/base. It is meant as the base of an image that adds the
# rest (see README.md): it declares no VOLUME, ENTRYPOINT or CMD.
#
# Based on frappe_docker v4.4.0+f16 images/layered/Containerfile (MIT,
# LICENSES/frappe_docker-MIT.txt). This header is the complete list of
# deviations:
#   - base and build images pinned by tag and digest (BASE_TAG/BASE_DIGEST,
#     BUILD_TAG/BUILD_DIGEST) instead of following FRAPPE_BRANCH, so
#     FRAPPE_BRANCH can be an exact Frappe tag; FRAPPE_IMAGE_PREFIX removed.
#     They have no defaults here, build.env is their one home, so Docker's
#     check InvalidDefaultArgInFrom is switched off (second line);
#   - apps.json is mandatory (upstream falls back to Frappe only without it);
#   - CACHE_BUST (optional upstream) is required and set by the build to the
#     apps.json checksum, because a changed build secret doesn't invalidate
#     the BuildKit cache;
#   - `bench init` without --verbose: it logged every file yarn copies,
#     thousands of lines per build; put it back for a run to debug a failing
#     install;
#   - rewrites sites/apps.txt in install order: frappe, then the apps.json
#     apps in their order (bench writes the directory listing order), failing
#     when apps/ holds anything else;
#   - caps app dependencies with a pip/uv constraint during `bench init`
#     where an app's range would move a Frappe requirement (Frappe's pins
#     win): holidays<0.110, as ERPNext's develop does; 0.110 needs
#     python-dateutil 4, Frappe ~=2.9. Remove it once an ERPNext v16 release
#     caps holidays;
#   - installs Ghostscript (PDF/A-3 for the e-invoice apps' ZUGFeRD PDFs);
#   - ends with the bench: no VOLUME, because an image built on it still
#     writes to sites/ (a VOLUME would discard that), and no ENTRYPOINT or CMD,
#     which that image sets.
# The two resources/*.sh scripts are vendored unchanged from the same release
# (upstream resources/core/).

ARG BASE_TAG
ARG BASE_DIGEST
ARG BUILD_TAG
ARG BUILD_DIGEST

FROM frappe/build:${BUILD_TAG}@${BUILD_DIGEST} AS builder

ARG FRAPPE_BRANCH
ARG FRAPPE_PATH=https://github.com/frappe/frappe

ARG CACHE_BUST

USER frappe

# The constraint caps (header); bench installs with uv, else pip.
RUN --mount=type=secret,id=apps_json,target=/opt/frappe/apps.json,uid=1000,gid=0 \
  : "${CACHE_BUST:?}" && \
  printf '%s\n' 'holidays<0.110' > /tmp/constraints.txt && \
  UV_CONSTRAINT=/tmp/constraints.txt PIP_CONSTRAINT=/tmp/constraints.txt \
  bench init --apps_path=/opt/frappe/apps.json \
    --frappe-branch=${FRAPPE_BRANCH} \
    --frappe-path=${FRAPPE_PATH} \
    --no-procfile \
    --no-backups \
    --skip-redis-config-generation \
    /home/frappe/frappe-bench && \
  cd /home/frappe/frappe-bench && \
  echo "{}" > sites/common_site_config.json && \
  find apps -mindepth 1 -path "*/.git" | xargs rm -fr && \
  env/bin/python -c 'import json, pathlib; \
names = ["frappe"] + [a["url"].rstrip("/").removesuffix(".git").rsplit("/", 1)[-1] for a in json.load(open("/opt/frappe/apps.json"))]; \
dirs = sorted(p.name for p in pathlib.Path("apps").iterdir() if p.is_dir()); \
assert sorted(names) == dirs, f"apps.json {names} vs apps/ {dirs}"; \
pathlib.Path("sites/apps.txt").write_text("\n".join(names) + "\n")' && \
  cat sites/apps.txt && \
  chmod -R g=u /home/frappe/frappe-bench

FROM frappe/base:${BASE_TAG}@${BASE_DIGEST} AS bench

USER frappe

COPY --from=builder --chown=frappe:0 /home/frappe/frappe-bench /home/frappe/frappe-bench

WORKDIR /home/frappe/frappe-bench

RUN chmod g=u /home/frappe/frappe-bench && \
  cp -r /home/frappe/frappe-bench/sites/assets /home/frappe/frappe-bench/assets && \
  rm -rf /home/frappe/frappe-bench/sites/assets

USER root
# Ghostscript (with its bundled srgb.icc): eu_einvoice converts invoice PDFs to
# PDF/A-3 before embedding the XML (ZUGFeRD). Without it the app falls back to
# a plain PDF, which strict validators reject.
RUN apt-get update && \
  DEBIAN_FRONTEND=noninteractive apt-get install --no-install-recommends -y ghostscript && \
  rm -rf /var/lib/apt/lists/*

COPY resources/main-entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 755 /usr/local/bin/entrypoint.sh

COPY resources/start.sh /usr/local/bin/start.sh
RUN chmod 755 /usr/local/bin/start.sh

USER frappe


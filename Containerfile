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
#     inputs' hash (scripts/bench-hash.sh), because a changed build secret
#     doesn't invalidate the BuildKit cache, and neither does BENCH_BUILD;
#   - `bench init` without --verbose: it logged every file yarn copies,
#     thousands of lines per build; put it back for a run to debug a failing
#     install;
#   - rewrites sites/apps.txt in install order: frappe, then the apps.json
#     apps in their order (bench writes the directory listing order). An
#     app's name is that of the directory bench cloned its URL into (bench
#     names it after the Python package, not the repository); fails when
#     apps/ holds a clone of anything else;
#   - removes the node_modules of the frontends inside the apps (Frappe's
#     flow, studio and island-toolchain, ERPNext's islands and banking): only
#     their build used them, about 1.6 GB. Each app's own node_modules stays:
#     the Socket.IO server, the Website Theme compiler and the browser's
#     /assets/<app>/node_modules load from it. Frappe Studio can't build the
#     bundle of a published Studio app (Publish logs a build error; migrate
#     passes). To use Studio, skip -path "*/studio/frontend/node_modules"
#     below and in the smoke test's check (about 360 MB);
#   - removes esbuild with its plugin for Vue, typescript and lucide-static
#     from Frappe's own node_modules, about 140 MB: only `bench build` and
#     Frappe's script for its icons use them, and the old Go inside esbuild
#     made up half of the fixable high and critical vulnerabilities
#     (2026-12-10). `bench build` therefore doesn't run in this image;
#   - moves sites/assets to assets/ in the builder (upstream copies it in
#     the final stage, which stores the assets twice);
#   - installs Debian's pending updates on top of frappe/base (ADR-003),
#     keeping frappe/base's edited configuration files (nginx.conf), then
#     gives group 0 nginx's directories again, as frappe/base does;
#   - installs Ghostscript (PDF/A-3 for haflinger_saddle's ZUGFeRD PDFs,
#     with the app's own output intent and sRGB profile);
#   - copies the notices saxonche's wheel lacks (LICENSES/saxonche/, ADR-006)
#     to /usr/local/share/licenses/saxonche/;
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

RUN --mount=type=secret,id=apps_json,target=/opt/frappe/apps.json,uid=1000,gid=0 \
  : "${CACHE_BUST:?}" && \
  bench init --apps_path=/opt/frappe/apps.json \
    --frappe-branch=${FRAPPE_BRANCH} \
    --frappe-path=${FRAPPE_PATH} \
    --no-procfile \
    --no-backups \
    --skip-redis-config-generation \
    /home/frappe/frappe-bench && \
  cd /home/frappe/frappe-bench && \
  echo "{}" > sites/common_site_config.json && \
  env/bin/python -c 'import json, os, pathlib, subprocess; \
norm = lambda u: u.strip().rstrip("/").removesuffix(".git").lower(); \
remote = lambda d: subprocess.run(["git", "-C", str(d), "remote", "get-url", "upstream"], capture_output=True, text=True, check=True).stdout; \
clones = {norm(remote(d)): d.name for d in pathlib.Path("apps").iterdir() if d.is_dir()}; \
urls = [norm(os.environ["FRAPPE_PATH"])] + [norm(a["url"]) for a in json.load(open("/opt/frappe/apps.json"))]; \
assert sorted(urls) == sorted(clones), f"FRAPPE_PATH and apps.json {urls} vs the clones in apps/ {sorted(clones)}"; \
pathlib.Path("sites/apps.txt").write_text("\n".join(clones[u] for u in urls) + "\n")' && \
  cat sites/apps.txt && \
  find apps -mindepth 1 -path "*/.git" | xargs rm -fr && \
  for app in apps/*/; do \
    find "$app" -path "${app}node_modules" -prune -o \
      -type d -name node_modules -prune -exec rm -rf {} + ; \
  done && \
  (cd apps/frappe/node_modules && \
    rm -rf esbuild esbuild-* @esbuild typescript lucide-static && \
    find .bin -xtype l -delete) && \
  mv sites/assets assets && \
  chmod -R g=u /home/frappe/frappe-bench

FROM frappe/base:${BASE_TAG}@${BASE_DIGEST} AS bench

USER frappe

COPY --from=builder --chown=frappe:0 /home/frappe/frappe-bench /home/frappe/frappe-bench

WORKDIR /home/frappe/frappe-bench

RUN chmod g=u /home/frappe/frappe-bench

USER root
# Debian's pending updates on top of frappe/base, in a layer of their own: the
# OS packages are as current as the day of the build (ADR-003). --with-new-pkgs:
# an update that needs a new package isn't held back. --force-confold: frappe/base
# edits /etc/nginx/nginx.conf, and a new one from Debian would stop dpkg at a
# prompt no one answers. Then group 0 gets nginx's directories back, as frappe/base
# sets them (an update may recreate them), so nginx runs under any uid in group 0.
RUN apt-get update && \
  DEBIAN_FRONTEND=noninteractive apt-get upgrade -y --no-install-recommends --with-new-pkgs \
    -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold && \
  rm -rf /var/lib/apt/lists/* && \
  chgrp -R 0 /etc/nginx /var/log/nginx /var/lib/nginx /run && \
  chmod -R g=u /etc/nginx /var/log/nginx /var/lib/nginx /run

# Ghostscript: haflinger_saddle converts the print of a sales invoice to
# PDF/A-3 with `gs` and its own pdfa/pdfa.ps and pdfa/sRGB2014.icc before
# embedding the XML (ZUGFeRD). Without it the app makes no ZUGFeRD PDF and the
# XML alone is the e-invoice.
RUN apt-get update && \
  DEBIAN_FRONTEND=noninteractive apt-get install --no-install-recommends -y ghostscript && \
  rm -rf /var/lib/apt/lists/*

# saxonche (Haflinger's) ships no licence files or notices (ADR-006).
COPY LICENSES/saxonche/ /usr/local/share/licenses/saxonche/

COPY resources/main-entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod 755 /usr/local/bin/entrypoint.sh

COPY resources/start.sh /usr/local/bin/start.sh
RUN chmod 755 /usr/local/bin/start.sh

USER frappe


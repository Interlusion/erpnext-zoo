# Building on the image

How to build your own image on `ghcr.io/interlusion/erpnext-zoo`: pin it, add your apps and scripts, and finish what the bench image leaves open. The image is built for our own use, without support ([ADR-004](../arc42/adr/ADR-004-for-our-own-use.md)); this guide describes what we do on it.

## 1. Pin a tag by digest

Take a main tag (`<ERPNext version>-<hash>`, never a `pr-` tag outside a test) and its digest:

```bash
docker buildx imagetools inspect ghcr.io/interlusion/erpnext-zoo:<tag>
gh attestation verify oci://ghcr.io/interlusion/erpnext-zoo:<tag> \
  --repo Interlusion/erpnext-zoo --source-ref refs/heads/main
```

The SBOM is checked the same way ([README, "Verifying"](../../README.md#verifying)).

Refer to it as `ghcr.io/interlusion/erpnext-zoo:<tag>@sha256:<digest>`. A tag is never overwritten ([ADR-001](../arc42/adr/ADR-001-tags-from-the-inputs.md)), but the digest also protects you against a registry that serves something else.

## 2. What the image holds

- The bench at `/home/frappe/frappe-bench`, owned by `frappe` (uid 1000, group 0, group rights equal to the owner's, so the image also runs under an arbitrary uid in group 0).
- `env/`: the Python virtualenv with Frappe and every app; `apps/`: their code, without `.git`.
- `sites/apps.txt`: frappe, then the apps of `apps.json` in its order, the order to install them on a site. `sites/common_site_config.json` is `{}`.
- `assets/`: the built web assets. `sites/assets` is gone; the entrypoint links it to `assets/` at container start, so a `sites` volume never keeps stale assets.
- `/usr/local/bin/entrypoint.sh` and `start.sh` (frappe_docker's, unchanged), Ghostscript, and what `frappe/base` brings (Node, nginx's entrypoint, `wait-for-it`, `jq`, the MariaDB client).
- Labels: `io.github.interlusion.erpnext-zoo.apps` (the apps with their pins), `io.github.interlusion.erpnext-zoo.inputs` (the inputs' hash), `org.opencontainers.image.revision` (the commit), `org.opencontainers.image.base.name` and `.base.digest` (the `frappe/base` it was built on), and the OCI `source`, `url`, `title`, `description` and `version`. Your image inherits them; set your own `title`, `description`, `version` and `url`.

It declares no `VOLUME`, `ENTRYPOINT` or `CMD`: those come last in your image.

## 3. Add your apps

An app without web assets (no `public/` directory) can be added in your image. As `frappe`, in the bench:

```Dockerfile
FROM ghcr.io/interlusion/erpnext-zoo:<tag>@sha256:<digest>

COPY --chown=frappe:0 --chmod=g=u my_app/ /home/frappe/frappe-bench/apps/my_app/
RUN env/bin/python -m pip install --quiet --no-cache-dir -e apps/my_app && \
  (env/bin/python -m pip check || true) && \
  sed -i -e '$a\' sites/apps.txt && echo my_app >> sites/apps.txt && \
  ln -s /home/frappe/frappe-bench/assets sites/assets && \
  bench compile-po-to-mo --app my_app && \
  rm sites/assets
```

- **pip or uv:** recent `frappe/base` images may have no pip in `env/`; then install with `uv pip install --no-cache --python env/bin/python -e apps/my_app`.
- **`pip check`** shows whether your app wants other versions of shared packages; Frappe's requirements must still hold ([ADR-002](../arc42/adr/ADR-002-frappe-requirements-win.md)).
- **`sites/apps.txt`:** append your apps after the image's, in the order they must be installed on a site.
- **Translations:** `bench compile-po-to-mo` writes into `sites/assets`, so link it to `assets/` for that step, as the entrypoint does at runtime.
- **Group rights:** files a `RUN` step creates belong to `frappe` without group write; give them `g=u` (for example `find … -newer <marker> -exec chmod g=u {} +`) if the image runs under an arbitrary uid.

An app with web assets needs `bench build`, and with it the toolchain of `frappe/build` and the Node packages of the apps' frontends, which this image doesn't have (the `Containerfile` header lists what it removes). Put such an app into `apps.json` of your own build of this repository instead. For the same reason Frappe Studio can't build the bundle of an app published from it.

## 4. Finish the image

```Dockerfile
# Your own scripts, environment and labels here.

VOLUME [ \
  "/home/frappe/frappe-bench/sites", \
  "/home/frappe/frappe-bench/logs" \
]
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["start.sh"]
```

`VOLUME` comes after every step that writes to `sites/`: what a later step writes there would be discarded.

## 5. Run it

As frappe_docker's images: the same image runs as backend (`start.sh`, gunicorn on port 8000), websocket (`node apps/frappe/socketio.js`), workers (`bench worker --queue …`) and scheduler (`bench schedule`), next to MariaDB, Redis or Valkey and nginx. Creating a site and installing apps on it is your deployment's job: install the apps in the order of `sites/apps.txt`. frappe_docker's docs cover the setup.

## References

- [README](../../README.md): contents, versions, tags, verification
- [REQ-001](../specs/req-001-bench-image.md)
- frappe_docker: [asset handling](https://github.com/frappe/frappe_docker/blob/v4.4.0+f16/docs/13-explanation/03-asset-handling.md)

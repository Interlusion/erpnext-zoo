# Building on the image

How to build your own image on `ghcr.io/interlusion/erpnext-zoo`: pin it, add your apps and scripts, and finish what the bench image leaves open. The image is built for our own use, without support ([ADR-004](../arc42/adr/ADR-004-for-our-own-use.md)); this guide describes what we do on it.

## 1. Pin a tag by digest

Take a main tag (`<ERPNext version>-<hash>`, never a `pr-` tag outside a test; the newest is the [latest release](https://github.com/Interlusion/erpnext-zoo/releases/latest)) and its digest:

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
- `/usr/local/bin/entrypoint.sh` and `start.sh` (frappe_docker's, unchanged), Ghostscript, and what `frappe/base` brings (Node, nginx's entrypoint, `wait-for-it`, `jq`, the MariaDB client, Chromium's headless shell at `/usr/lib/chromium/chromium-headless-shell`).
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

An app with web assets needs `bench build`, and with it the toolchain of `frappe/build`, esbuild and the Node packages of the apps' frontends, which this image doesn't have (the `Containerfile` header lists what it removes). Put such an app into `apps.json` of your own build of this repository instead. For the same reason Frappe Studio can't build the bundle of an app published from it: Publish logs a build error, `bench migrate` still passes. The `Containerfile` header says how to keep Studio's packages.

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

**A tested example.** CI runs such a stack on every image before it is published, so it is a working starting point:

- [`scripts/site-test.compose.yaml`](../../scripts/site-test.compose.yaml): the services with their commands, frappe_docker's entrypoint for each (the image has none), and nginx's environment.
- [`scripts/site-test.sh`](../../scripts/site-test.sh): the configuration (`bench set-config -g …`: database, Redis, Socket.IO port, `chromium_path`) and `bench new-site` with the apps of `sites/apps.txt`.
- `scripts/site-test.sh <image>` runs the whole test on an amd64 host with Docker and removes the stack at the end.

It is a throwaway test stack: no scheduler, no published port, passwords in plain text, one Redis for cache and queue. For a deployment, follow frappe_docker's docs.

**Web server.** Run the backend with an init process: `init: true` in Compose, `docker run --init`. `start.sh` otherwise makes gunicorn PID 1, which inherits every process left behind in the container, such as one started by a `docker exec` that has ended. gunicorn 23 takes such a process for a worker of its own: if it exits with code 3 or 4, gunicorn logs "Worker failed to boot" or "App failed to load" and stops, and the web server with it.

**PDFs.** Frappe prints PDFs with the generator its print format names, else with the site's default (Print Settings, PDF Generator; wkhtmltopdf is deprecated and goes in v17). That default is PlutoPrint on a site created with Frappe v16.68 or later; one created before keeps its setting, usually Chrome. ERPNext's own print formats name Chrome, and Frappe takes it for what PlutoPrint can't print (JavaScript, CSS grid), so every site needs it: point it at the image's Chromium, as frappe_docker's configurator does: `bench set-config -g chromium_path /usr/lib/chromium/chromium-headless-shell`. Without `chromium_path`, Frappe downloads a Chromium of its own into the bench at the first print, in every container that prints, from the internet; in CI that Chromium did not start, and printing failed.

**Flow server.** From v16.60, Frappe's agent module Flow talks to one server per bench over the socket `flow-server/flow.sock` in the bench; without it Flow answers "flow server unreachable". By default (`flow_server_manager` unset or `local` in `common_site_config.json`) Frappe starts that server itself, in whichever container runs `bench new-site`, `bench migrate` or `bench flow-server start`, and it ends with that container. To run it for good, give it a service of its own:

1. **In your image**, as `frappe` before `VOLUME`: `RUN mkdir flow-server`. The image has no such directory, so a new named volume there would belong to root and the server couldn't write to it.
2. **Share two volumes** between this service, the web server and the workers, all as uid 1000: `/home/frappe/frappe-bench/flow-server` (the socket) and `sites`.
3. **Tell it where the web server is**: `bench set-config -g flow_server_url http://<backend service>:8000`, before its first start. It calls the web server back for tools and finished runs, by default on `127.0.0.1`, which is its own container.
4. **Run it** with the environment `FLOW_SERVER_MANAGER=supervisor` and the command `bash -c 'rm -f flow-server/daemon.pid && exec bench flow-server serve'`. Frappe looks up the process of a `daemon.pid` it finds with `ps`, which the image doesn't have, so without the `rm` every start after the first fails.

Its first start sets `flow_server_manager: supervisor` for the bench, and Frappe stops starting servers itself. CI doesn't test this setup. Without Flow in use, none of this is needed.

## 6. Move to a new tag

A new tag can bring database patches, which `bench migrate` applies and can't take back.

1. **Read the releases** between your tag and the new one ([releases](https://github.com/Interlusion/erpnext-zoo/releases): the versions that changed), and the release notes of the apps that changed.
2. **Build and test your image** on the new tag, on a copy of a site restored from a backup, before production.
3. **Back up** each site in a backend container, with its files: `bench --site <site> backup --with-files`. Copy the backup out of the `sites` volume (`sites/<site>/private/backups/`), together with `sites/<site>/site_config.json`: its `encryption_key` decrypts the stored passwords, and a restore without it loses them.
4. **Switch**:
   1. `bench --site <site> set-maintenance-mode on`, and stop the workers and the scheduler. Maintenance mode still serves reads; `bench set-config -g allow_reads_during_maintenance 0` stops those too.
   2. An app the new image drops: `uninstall-app` with the old image, now (below).
   3. Start the backend on the new image.
   4. If the new image adds or drops an app, replace `sites/apps.txt`: the `sites` volume keeps the old one, and `install-app` refuses an app that isn't in it ("App … not in apps.txt"). frappe_docker's configurator rewrites it at each start; without one:

      ```bash
      docker run --rm --entrypoint cat <new image> sites/apps.txt > apps.txt
      docker compose exec -T backend sh -c 'cat > sites/apps.txt' < apps.txt
      ```

   5. `bench --site <site> migrate` once, in one container. If it fails, leave maintenance mode on and back out (below). On Kubernetes, don't go by the status of the migrate jobs of frappe's Helm chart (`jobs.migrate`, `jobs.migrateMultipleSites`; seen in 8.0.96): they switch maintenance mode off and count as complete even when the migration fails. Read the job's log, or run a job of your own whose script starts with `set -e`.
   6. An app the new image adds: `bench --site <site> install-app <app>`, in the order of `sites/apps.txt`.
   7. Start the other services on the new image. Once every service runs the new image, `bench --site <site> clear-cache`: the Redis cache all services share can still name the old image's asset bundles, and Chromium PDFs then fail with "Attempted Unauthorized File Access" or lack Frappe's print stylesheet. Then `set-maintenance-mode off`.
5. **Back out** by restoring, not by starting the old image: a migrated database doesn't fit the old code. Start the old image and `bench --site <site> restore <database backup> --with-public-files <…> --with-private-files <…>`.

**An app the new image drops.** `bench --site <site> uninstall-app <app>` deletes the app's DocTypes with their records, but not the custom fields it added without naming its module. Those stay on the forms with their values. One that links to a deleted DocType blocks every change of its form, other apps' installs included ("Options must be a valid DocType for field …"), so delete it right after the uninstall; the column and its values stay in the database. Known so far:

- **eu_einvoice** (dropped for haflinger_saddle after `16.63.0-d2f2f87ca8e793ed`): `bench --site <site> execute frappe.delete_doc --args '["Custom Field", "Purchase Invoice-e_invoice_import"]'`. Its E Invoice Import records go with the uninstall. Its other fields (buyer reference, electronic address, e-invoice profile …) stay, but haflinger_saddle doesn't read them; it has fields of its own.

CI moves a site from the previous main tag to each new image before publishing it ([REQ-001-PRS-F013](../specs/req-001-bench-image.md)), with every app but without your data and apps; step 2 is still yours.

## References

- [README](../../README.md): contents, versions, tags, verification
- [Maintaining the image](maintaining.md): CI, updates
- [REQ-001](../specs/req-001-bench-image.md)
- frappe_docker: [asset handling](https://github.com/frappe/frappe_docker/blob/v4.4.1+f16/docs/13-explanation/03-asset-handling.md)

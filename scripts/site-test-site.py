"""Runs in the backend container of the site test (scripts/site-test.sh),
against a running stack. Prints one line per check and exits 1 if any failed.
Env: ADDED, the apps a move to this image installed on the site afterwards
(space-separated), which install-app put after the others.
Usage: env/bin/python site-test-site.py <site>"""

import json
import os
import re
import subprocess
import sys
import time
import urllib.request
from pathlib import Path

BENCH = Path("/home/frappe/frappe-bench")
SITE = sys.argv[1]
FRONTEND = "http://frontend:8080"
failures = []


def check(ok, msg):
	print(("ok    " if ok else "FAIL  ") + msg, flush=True)
	if not ok:
		failures.append(msg)


def get(path, timeout=30):
	req = urllib.request.Request(FRONTEND + path, headers={"Host": SITE})
	with urllib.request.urlopen(req, timeout=timeout) as r:
		return r.status, r.read()


def wait_for(what, probe, seconds):
	"""Calls probe() until it returns a true value; returns it or None."""
	deadline, last = time.monotonic() + seconds, None
	while time.monotonic() < deadline:
		try:
			if result := probe():
				return result
		except Exception as e:
			last = e
		time.sleep(2)
	print(f"info  {what}: gave up after {seconds} s ({last!r})", flush=True)
	return None


# Through nginx: gunicorn answers, assets and Socket.IO are served.
pong = wait_for("ping", lambda: b"pong" in get("/api/method/ping")[1], 180)
check(bool(pong), "GET /api/method/ping through nginx answers pong")
try:
	status, body = get("/login")
	check(status == 200 and b"<html" in body.lower(), f"GET /login: {status}, {len(body)} bytes")
except Exception as e:
	check(False, f"GET /login: {e!r}")

try:
	assets = json.loads((BENCH / "sites/assets/assets.json").read_text())
except Exception as e:
	assets = {}
	check(False, f"sites/assets/assets.json: {e!r}")
missing = [p for p in assets.values() if not (BENCH / "sites" / p.lstrip("/")).is_file()]
check(bool(assets) and not missing, f"assets.json: {len(assets)} bundles, all on disk" + (f"; missing {missing[:5]}" if missing else ""))
for app in sorted({p.split("/")[2] for p in assets.values() if p.startswith("/assets/")}):
	path = next(p for p in assets.values() if p.startswith(f"/assets/{app}/"))
	try:
		status, body = get(path)
		check(status == 200 and body, f"GET {path}: {status}, {len(body)} bytes")
	except Exception as e:
		check(False, f"GET {path}: {e!r}")


def served(paths, what):
	"""GETs each path through nginx; one line for all of them."""
	bad = []
	for path in sorted(paths):
		try:
			status, _ = get(path)
			if status != 200:
				bad.append(f"{path} ({status})")
		except Exception as e:
			bad.append(f"{path} ({e!r})")
	check(bool(paths) and not bad, f"{len(paths)} {what} served" + (f"; not: {bad[:5]}" if bad else "")
		+ ("" if paths else " (none found: the search has gone stale)"))


# What the browser loads at run time besides the bundles: the libraries the
# bundles name under /assets/<app>/node_modules, such as qz-tray for printing,
# and the directories a bundle adds the file to at run time (a path ending in
# /), such as ace-builds for the code editor. The build removes the frontends'
# node_modules (Containerfile), so each has to be there. Finding none means the
# search has gone stale, not that all is well.
library = re.compile(rb"/?assets/[a-z0-9_]+/node_modules/[^\"'\s)`${},]+")
files, dirs = set(), set()
for dist in (BENCH / "sites/assets").glob("*/dist"):
	for root, _, names in os.walk(dist):
		for name in names:
			if name.endswith((".js", ".css")):
				for m in library.findall((Path(root) / name).read_bytes()):
					path = "/" + m.decode().lstrip("/")
					if path.endswith("/"):
						dirs.add(path)
					elif path.endswith((".js", ".css")):
						files.add(path)
served(files, "libraries the bundles name under node_modules")
gone = sorted(d for d in dirs if not (BENCH / "sites" / d.lstrip("/")).is_dir())
check(bool(dirs) and not gone, f"{len(dirs)} node_modules directories the bundles name on disk"
	+ (f"; missing: {gone[:5]}" if gone else "") + ("" if dirs else " (none found: the search has gone stale)"))

# Socket.IO loads each app's realtime/handlers.js only for a signed-in
# connection, and merely warns when one fails: load each directly.
for handlers in sorted((BENCH / "apps").glob("*/realtime/handlers.js")):
	r = subprocess.run(["node", "-e", "require(process.argv[1])", str(handlers)], check=False, capture_output=True, text=True)
	check(r.returncode == 0, f"{handlers.relative_to(BENCH)} loads" + (f": {r.stderr.strip()[-300:]}" if r.returncode else ""))

sio = wait_for("socket.io", lambda: get("/socket.io/?EIO=4&transport=polling")[1], 60)
check(bool(sio) and sio.startswith(b"0{"), f"Socket.IO handshake through nginx ({(sio or b'')[:40]!r})")

# In the site: the apps, a printed PDF, a background job.
os.chdir(BENCH / "sites")
import frappe  # noqa: E402

frappe.init(site=SITE, sites_path=".")
frappe.connect()

# In the order of sites/apps.txt; apps a move installed later come last, in
# that order too.
apps = (BENCH / "sites/apps.txt").read_text().split()
added = os.environ.get("ADDED", "").split()
expected = [a for a in apps if a not in added] + [a for a in apps if a in added]
installed = frappe.get_installed_apps()
check(installed == expected, f"installed apps {' '.join(installed)} (expected: {' '.join(expected)})")

# A custom field linking to a DocType that is gone (left by an app's
# uninstall) blocks every change of its form, other apps' installs included.
doctypes = set(frappe.get_all("DocType", pluck="name", limit_page_length=0)) | {"[Select]", "Loading..."}
links = frappe.get_all("Custom Field", filters={"fieldtype": ["in", ["Link", "Table", "Table MultiSelect"]]},
	fields=["name", "options"], limit_page_length=0)
dangling = sorted(f.name for f in links if f.options not in doctypes)
check(not dangling, f"custom fields link to existing DocTypes ({len(links)} checked)" + (f": not {', '.join(dangling)}" if dangling else ""))

# The icons the desk loads and the logos of the apps screen, from the paths
# the apps' hooks name.
images = list(frappe.get_hooks("app_include_icons"))
images += [e.get("logo") for e in frappe.get_hooks("add_to_apps_screen") if isinstance(e, dict)]
served({i for i in images if isinstance(i, str) and i.startswith("/assets/")}, "icons and logos the hooks name")

# With Frappe's default generator, Chrome, from frappe/base's Chromium
# (chromium_path, as frappe_docker's configurator sets it): without it, Frappe
# downloads a Chromium of its own into the bench at the first print.
try:
	generator = frappe.db.get_single_value("Print Settings", "pdf_generator")
	pdf = frappe.get_print("User", "Administrator", as_pdf=True)
	check(pdf[:5] == b"%PDF-", f"User Administrator printed as PDF with {generator} ({len(pdf)} bytes)")
except Exception as e:
	check(False, f"print as PDF: {e!r}")
check(not (BENCH / "chromium").exists(), "no Chromium downloaded into the bench")

# $primary is Bootstrap's: the theme only compiles when the import of
# Bootstrap from frappe's node_modules works.
try:
	theme = frappe.get_doc(
		{
			"doctype": "Website Theme",
			"theme": "Site Test",
			"custom_scss": ".site-test { color: $primary; } .site-test-own { color: #123457; }",
		}
	).insert()
	frappe.db.commit()
	status, css = get(theme.theme_url)
	compiled = status == 200 and b"123457" in css and re.search(rb"\.site-test\s*\{\s*color:", css)
	check(bool(compiled), f"Website Theme compiled against Bootstrap with node and sass: {theme.theme_url}")
except Exception as e:
	check(False, f"Website Theme: {e!r}")

try:
	job = frappe.enqueue("frappe.utils.now", queue="short", enqueue_after_commit=False)

	def done():
		job.refresh()
		return job.get_status() in ("finished", "failed") and job.get_status()

	status = wait_for("background job", done, 120)
	check(status == "finished", f"background job on the short queue: {status or 'not done'}")
except Exception as e:
	check(False, f"background job: {e!r}")

frappe.destroy()
print(f"\n{len(failures)} check(s) failed" if failures else "\nall checks passed")
raise SystemExit(1 if failures else 0)

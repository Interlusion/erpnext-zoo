"""Runs in the backend container of the site test (scripts/site-test.sh),
against a running stack. Prints one line per check and exits 1 if any failed.
Usage: env/bin/python site-test-site.py <site>"""

import json
import os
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

sio = wait_for("socket.io", lambda: get("/socket.io/?EIO=4&transport=polling")[1], 60)
check(bool(sio) and sio.startswith(b"0{"), f"Socket.IO handshake through nginx ({(sio or b'')[:40]!r})")

# In the site: the apps, a printed PDF, a background job.
os.chdir(BENCH / "sites")
import frappe  # noqa: E402

frappe.init(site=SITE, sites_path=".")
frappe.connect()

apps = (BENCH / "sites/apps.txt").read_text().split()
installed = frappe.get_installed_apps()
check(installed == apps, f"installed apps {' '.join(installed)} (sites/apps.txt: {' '.join(apps)})")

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

try:
	theme = frappe.get_doc(
		{"doctype": "Website Theme", "theme": "Site Test", "custom_scss": "body { color: #123457; }"}
	).insert()
	frappe.db.commit()
	status, css = get(theme.theme_url)
	check(status == 200 and b"123457" in css, f"Website Theme compiled with node and sass: {theme.theme_url}")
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

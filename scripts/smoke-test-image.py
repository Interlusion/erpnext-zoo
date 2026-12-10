"""Runs inside the image (scripts/smoke-test.sh). Prints one line per check
and exits 1 if any failed. Env: PINS (JSON list of [repository, pin], frappe
first, then the apps.json apps in their order). An app's name can differ from
its repository's; the build wrote the names to sites/apps.txt in this order."""

import importlib
import json
import os
import re
import shutil
import subprocess
from importlib.metadata import PackageNotFoundError, requires, version
from pathlib import Path

BENCH = Path("/home/frappe/frappe-bench")
PINS = json.loads(os.environ["PINS"])
failures = []


def check(ok, msg):
	print(("ok    " if ok else "FAIL  ") + msg)
	if not ok:
		failures.append(msg)


# App set: one app per pin in install order, frappe first, each importable
# and at its pin (a swapped order shows as a version mismatch).
installed = (BENCH / "sites/apps.txt").read_text().split()
check(
	len(installed) == len(PINS) and installed[:1] == ["frappe"],
	f"sites/apps.txt is {' '.join(installed)} ({len(PINS)} expected, frappe first)",
)
for app, (repo, pin) in zip(installed, PINS):
	label = app if app == repo else f"{app} ({repo})"
	try:
		have = getattr(importlib.import_module(app), "__version__", "?")
	except Exception as e:
		check(False, f"import {label}: {e!r}")
		continue
	if re.fullmatch(r"v\d+\.\d+\.\d+", pin):
		check(have == pin[1:], f"{label} {have} matches pin {pin}")
	else:
		print(f"info  {label} {have} (commit pin {pin[:12]})")

# Requirements: Frappe's own pins hold (ADR-002: an app's range must not move
# a shared package), and so does every other installed package's (what
# `pip check` reports; the env may have no pip).
try:
	from packaging.requirements import Requirement
except ImportError:
	check(False, "packaging is importable (needed to check the requirements)")
else:
	from importlib.metadata import distributions

	def broken(dist_name, reqs):
		bad = []
		for spec in reqs or []:
			req = Requirement(spec)
			if req.marker and not req.marker.evaluate({"extra": ""}):
				continue
			try:
				have = version(req.name)
			except PackageNotFoundError:
				bad.append(f"{dist_name}: {req.name} missing ({req})")
				continue
			if not req.specifier.contains(have, prereleases=True):
				bad.append(f"{dist_name}: {req.name} {have} (requires {req.specifier})")
		return bad

	bad = broken("frappe", requires("frappe"))
	check(not bad, "Frappe's requirements satisfied" + (": " + "; ".join(bad) if bad else ""))
	names = sorted({d.metadata["Name"] for d in distributions()} - {"frappe"}, key=str.lower)
	bad = [b for name in names for b in broken(name, requires(name))]
	check(not bad, f"requirements of the other {len(names)} packages satisfied" + (": " + "; ".join(bad) if bad else ""))

# What frappe_docker's layered image provides.
check(os.getuid() == 1000, f"runs as uid 1000 (is {os.getuid()})")
check((BENCH / "assets/frappe").is_dir(), "baked assets in frappe-bench/assets")
check(not (BENCH / "sites/assets").exists(), "no sites/assets (moved to frappe-bench/assets)")
check((BENCH / "env/bin/gunicorn").is_file(), "env/bin/gunicorn")
check((BENCH / "apps/frappe/socketio.js").is_file(), "apps/frappe/socketio.js")
check((BENCH / "apps/frappe/node_modules/socket.io").is_dir(), "apps/frappe/node_modules has socket.io")
# Only each app's own node_modules (the build removes its frontends').
nested = []
for app in (BENCH / "apps").iterdir():
	for root, dirs, _ in os.walk(app):
		if "node_modules" in dirs:
			dirs.remove("node_modules")
			if Path(root) != app and not os.path.islink(os.path.join(root, "node_modules")):
				nested.append(os.path.relpath(root, BENCH / "apps") + "/node_modules")
check(not nested, "no node_modules of the apps' frontends" + (f": {nested[:5]}" if nested else ""))
for script in ["entrypoint.sh", "start.sh"]:
	path = Path("/usr/local/bin") / script
	check(path.is_file() and os.access(path, os.X_OK), f"{path} executable")
for cmd in ["bench", "node", "nginx-entrypoint.sh", "wait-for-it", "jq", "mariadb", "gs"]:
	check(shutil.which(cmd) is not None, f"{cmd} on PATH")
# Group 0 with the owner's rights (g=u), so the bench runs under an arbitrary
# uid in group 0; the builder sets them, as frappe_docker's does.
for rel in ["", "sites", "sites/apps.txt", "apps/frappe", "apps/frappe/frappe/__init__.py"]:
	st = (BENCH / rel).stat()
	user, group = (st.st_mode >> 6) & 7, (st.st_mode >> 3) & 7
	check(st.st_gid == 0 and group == user, f"frappe-bench/{rel} group 0 with g=u (gid {st.st_gid}, mode {st.st_mode & 0o777:o})")

# Frappe's default PDF generator, Chrome, runs frappe/base's Chromium where
# frappe_docker's configurator points chromium_path.
chromium = "/usr/lib/chromium/chromium-headless-shell"
try:
	chromium_version = subprocess.run([chromium, "--version"], capture_output=True, text=True, check=True).stdout.strip()
	check(chromium_version.startswith("Chromium "), f"{chromium} runs ({chromium_version})")
except Exception as e:
	check(False, f"{chromium}: {e!r}")

# PDF/A-3 conversion the way eu_einvoice does it: srgb.icc from Ghostscript's
# iccprofiles directory (found via `gs -h`), PDFA_def.ps, pdfwrite.
try:
	gs_help = subprocess.run(["gs", "-h"], capture_output=True, text=True, check=True).stdout
	m = re.search(r"Search path:([\s\S]+) (\/.+\/lib) ([\s\S]+)Ghostscript", gs_help, re.DOTALL)
	icc_dir = os.path.join(m.group(2).strip()[:-4], "iccprofiles") if m else ""
	check(os.path.isfile(os.path.join(icc_dir, "srgb.icc")), f"srgb.icc in Ghostscript's iccprofiles ({icc_dir or 'not found'})")
	pdf = subprocess.run(["gs", "-q", "-sDEVICE=pdfwrite", "-o", "-", "-c", "showpage"], capture_output=True, check=True).stdout
	pdfa = subprocess.run(
		["gs", "-q", "-sstdout=%stderr", "-dPDFA=3", "-dBATCH", "-dNOPAUSE", "-dPDFACompatibilityPolicy=2",
		 "-sColorConversionStrategy=RGB", "--permit-file-read=srgb.icc", "-sDEVICE=pdfwrite",
		 "-sOutputFile=-", "PDFA_def.ps", "-"],
		cwd=icc_dir or None, input=pdf, capture_output=True, check=True).stdout
	check(b"pdfaid" in pdfa, f"PDF/A-3 conversion ({len(pdfa)} bytes, pdfaid marker)")
except Exception as e:
	check(False, f"PDF/A-3 conversion: {e!r}")

print(f"\n{len(failures)} check(s) failed" if failures else "\nall checks passed")
raise SystemExit(1 if failures else 0)

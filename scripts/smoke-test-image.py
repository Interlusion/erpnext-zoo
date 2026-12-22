"""Runs inside the image (scripts/smoke-test.sh). Prints one line per check
and exits 1 if any failed. Env: PINS (JSON list of [app, pin], frappe
first, then the apps.json apps in their order; an app's name is its
repository's, "-" as "_")."""

import importlib
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from importlib.metadata import PackageNotFoundError, requires, version
from pathlib import Path

BENCH = Path("/home/frappe/frappe-bench")
PINS = json.loads(os.environ["PINS"])
failures = []


def check(ok, msg):
	print(("ok    " if ok else "FAIL  ") + msg)
	if not ok:
		failures.append(msg)


# App set: the pinned apps in install order, frappe first, each importable and
# at its pin.
# REQ-001-D032
installed = (BENCH / "sites/apps.txt").read_text().split()
check(
	installed == [name for name, _ in PINS],
	f"sites/apps.txt is {' '.join(installed)} (expected: {' '.join(name for name, _ in PINS)})",
)
# REQ-001-D031
for app, (repo, pin) in zip(installed, PINS, strict=False):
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

# ADR-006: saxonche runs only in Haflinger's worker process, never in the
# process that imports the apps and Haflinger; and the image carries the
# notices compiled for the saxonche it holds.
try:
	# REQ-001-D034
	importlib.import_module("haflinger")
	check("saxonche" not in sys.modules, "importing the apps and Haflinger leaves saxonche unloaded")
except Exception as e:
	check(False, f"import haflinger: {e!r}")
# REQ-001-D035
notices = Path("/usr/local/share/licenses/saxonche")
compiled = re.search(r"^Compiled for: saxonche (\S+)$", (notices / "README.md").read_text(), re.M) if (notices / "README.md").is_file() else None
try:
	saxonche = version("saxonche")
except PackageNotFoundError:
	saxonche = None
check(
	compiled is not None and saxonche == compiled.group(1) and (notices / "saxon/LICENSE.txt").is_file(),
	f"saxonche {saxonche}: notices in {notices}, compiled for {compiled.group(1) if compiled else 'none found'}",
)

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

	# REQ-001-D141
	bad = broken("frappe", requires("frappe"))
	check(not bad, "Frappe's requirements satisfied" + (": " + "; ".join(bad) if bad else ""))
	# REQ-001-D033
	names = sorted({d.metadata["Name"] for d in distributions()} - {"frappe"}, key=str.lower)
	bad = [b for name in names for b in broken(name, requires(name))]
	check(not bad, f"requirements of the other {len(names)} packages satisfied" + (": " + "; ".join(bad) if bad else ""))

# What frappe_docker's layered image provides.
# REQ-001-D036
check(os.getuid() == 1000, f"runs as uid 1000 (is {os.getuid()})")
# REQ-001-D038
check((BENCH / "assets/frappe").is_dir(), "baked assets in frappe-bench/assets")
check(not (BENCH / "sites/assets").exists(), "no sites/assets (moved to frappe-bench/assets)")
# REQ-001-D039
check((BENCH / "env/bin/gunicorn").is_file(), "env/bin/gunicorn")
check((BENCH / "apps/frappe/socketio.js").is_file(), "apps/frappe/socketio.js")
check((BENCH / "apps/frappe/node_modules/socket.io").is_dir(), "apps/frappe/node_modules has socket.io")
# Only each app's own node_modules (the build removes its frontends'), and no
# build tools in it, at any depth.
BUILD_TOOLS = re.compile(r"@?esbuild|esbuild-.*|typescript|lucide-static")
nested, tools = [], []
for app in (BENCH / "apps").iterdir():
	for root, dirs, _ in os.walk(app):
		if "node_modules" in dirs:
			dirs.remove("node_modules")
			if Path(root) != app and not os.path.islink(os.path.join(root, "node_modules")):
				nested.append(os.path.relpath(root, BENCH / "apps") + "/node_modules")
	for modules in [app / "node_modules", *(app / "node_modules").rglob("node_modules")]:
		if modules.is_dir():
			tools += [str(d.relative_to(BENCH / "apps")) for d in modules.iterdir() if BUILD_TOOLS.fullmatch(d.name)]
# REQ-001-D040
check(not nested, "no node_modules of the apps' frontends" + (f": {nested[:5]}" if nested else ""))
# REQ-001-D041
check(not tools, "no esbuild, typescript or lucide-static in the apps' node_modules" + (f": {tools[:5]}" if tools else ""))
# REQ-001-D039
for script in ["entrypoint.sh", "start.sh"]:
	path = Path("/usr/local/bin") / script
	check(path.is_file() and os.access(path, os.X_OK), f"{path} executable")
# REQ-001-D042
for cmd in ["bench", "node", "nginx-entrypoint.sh", "wait-for-it", "jq", "mariadb", "gs"]:
	check(shutil.which(cmd) is not None, f"{cmd} on PATH")
# Group 0 with the owner's rights (g=u), so the bench runs under an arbitrary
# uid in group 0; the builder sets them, as frappe_docker's does.
# REQ-001-D037
for rel in ["", "sites", "sites/apps.txt", "apps/frappe", "apps/frappe/frappe/__init__.py"]:
	st = (BENCH / rel).stat()
	user, group = (st.st_mode >> 6) & 7, (st.st_mode >> 3) & 7
	check(st.st_gid == 0 and group == user, f"frappe-bench/{rel} group 0 with g=u (gid {st.st_gid}, mode {st.st_mode & 0o777:o})")

# Frappe's PDF generator Chrome, which ERPNext's print formats name, runs
# frappe/base's Chromium where frappe_docker's configurator points
# chromium_path.
# REQ-001-D043
chromium = "/usr/lib/chromium/chromium-headless-shell"
try:
	chromium_version = subprocess.run([chromium, "--version"], capture_output=True, text=True, check=True).stdout.strip()
	check(chromium_version.startswith("Chromium "), f"{chromium} runs ({chromium_version})")
except Exception as e:
	check(False, f"{chromium}: {e!r}")

# PDF/A-3 conversion as haflinger_saddle does it for its ZUGFeRD PDF
# (haflinger_saddle/zugferd.py): Ghostscript from PATH, in a folder with the
# print and the app's own pdfa/pdfa.ps and pdfa/sRGB2014.icc, SAFER, allowed
# to read only the profile. The result is read with pypdf (Frappe's), not
# searched as bytes: the catalog may sit in a compressed object stream.
# REQ-001-D075
spec = importlib.util.find_spec("haflinger_saddle")
pdfa_files = Path(spec.origin).parent / "pdfa" if spec and spec.origin else None
if pdfa_files is None or not all((pdfa_files / f).is_file() for f in ("pdfa.ps", "sRGB2014.icc")):
	check(False, f"haflinger_saddle's pdfa.ps and sRGB2014.icc ({pdfa_files or 'app not found'}): PDF/A-3 conversion not checked")
else:
	try:
		from pypdf import PdfReader

		pdf = subprocess.run(["gs", "-q", "-sDEVICE=pdfwrite", "-o", "-", "-c", "showpage"], capture_output=True, check=True).stdout
		with tempfile.TemporaryDirectory() as folder:
			work = Path(folder)
			(work / "printed.pdf").write_bytes(pdf)
			for name in ("pdfa.ps", "sRGB2014.icc"):
				shutil.copyfile(pdfa_files / name, work / name)
			subprocess.run(
				["gs", "-q", "-dSAFER", "-dBATCH", "-dNOPAUSE", "-dPDFA=3", "-dPDFACompatibilityPolicy=2",
				"-sColorConversionStrategy=RGB", "-sDEVICE=pdfwrite", "--permit-file-read=sRGB2014.icc",
				"-sOutputFile=pdfa.pdf", "pdfa.ps", "printed.pdf"],
				cwd=work, capture_output=True, check=True)
			root = PdfReader(work / "pdfa.pdf").trailer["/Root"]
			xmp = root["/Metadata"].get_object().get_data() if "/Metadata" in root else b""
			intents = root.get("/OutputIntents") or []
		part = re.search(rb"pdfaid:part(?:=['\"]|>)(\d)", xmp)
		check(part is not None and part.group(1) == b"3" and len(intents) > 0,
			f"PDF/A-3 conversion (pdfaid:part {part.group(1).decode() if part else 'missing'}, {len(intents)} output intent(s))")
	except Exception as e:
		check(False, f"PDF/A-3 conversion: {e!r}")

print(f"\n{len(failures)} check(s) failed" if failures else "\nall checks passed")
raise SystemExit(1 if failures else 0)

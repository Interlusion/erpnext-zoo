"""Runs in the backend container of the site test (scripts/site-test.sh),
against a running stack. Prints one line per check and exits 1 if any failed.
Env: ADDED, the apps a move to this image installed on the site afterwards
(space-separated), which install-app put after the others.
Usage: env/bin/python site-test-site.py <site>"""

import io
import json
import os
import re
import subprocess
import sys
import time
import urllib.request
from datetime import datetime
from importlib.metadata import requires
from pathlib import Path
from zoneinfo import ZoneInfo

import requests
from haflinger import is_valid, read_invoice, validate
from haflinger.pdf import extract_xml
from packaging.requirements import Requirement
from pypdf import PdfReader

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
# REQ-001-D128
pong = wait_for("ping", lambda: b"pong" in get("/api/method/ping")[1], 180)
check(bool(pong), "GET /api/method/ping through nginx answers pong")
try:
	status, body = get("/login")
	check(status == 200 and b"<html" in body.lower(), f"GET /login: {status}, {len(body)} bytes")
except Exception as e:
	check(False, f"GET /login: {e!r}")

# REQ-001-D129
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
# REQ-001-D130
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
# REQ-001-D127
for handlers in sorted((BENCH / "apps").glob("*/realtime/handlers.js")):
	r = subprocess.run(["node", "-e", "require(process.argv[1])", str(handlers)], check=False, capture_output=True, text=True)
	check(r.returncode == 0, f"{handlers.relative_to(BENCH)} loads" + (f": {r.stderr.strip()[-300:]}" if r.returncode else ""))

# REQ-001-D132
sio = wait_for("socket.io", lambda: get("/socket.io/?EIO=4&transport=polling")[1], 60)
check(bool(sio) and sio.startswith(b"0{"), f"Socket.IO handshake through nginx ({(sio or b'')[:40]!r})")

# In the site: the apps, a printed PDF, a background job.
os.chdir(BENCH / "sites")
import frappe  # noqa: E402
from frappe.utils.print_utils import resolve_pdf_generator  # noqa: E402

frappe.init(site=SITE, sites_path=".")
frappe.connect()

# In the order of sites/apps.txt; apps a move installed later come last, in
# that order too.
# REQ-001-D122
apps = (BENCH / "sites/apps.txt").read_text().split()
added = os.environ.get("ADDED", "").split()
expected = [a for a in apps if a not in added] + [a for a in apps if a in added]
installed = frappe.get_installed_apps()
check(installed == expected, f"installed apps {' '.join(installed)} (expected: {' '.join(expected)})")

# A custom field linking to a DocType that is gone (left by an app's
# uninstall) blocks every change of its form, other apps' installs included.
# REQ-001-D123
doctypes = set(frappe.get_all("DocType", pluck="name", limit_page_length=0)) | {"[Select]", "Loading..."}
links = frappe.get_all("Custom Field", filters={"fieldtype": ["in", ["Link", "Table", "Table MultiSelect"]]},
	fields=["name", "options"], limit_page_length=0)
dangling = sorted(f.name for f in links if f.options not in doctypes)
check(not dangling, f"custom fields link to existing DocTypes ({len(links)} checked)" + (f": not {', '.join(dangling)}" if dangling else ""))

# The icons the desk loads and the logos of the apps screen, from the paths
# the apps' hooks name.
# REQ-001-D131
images = list(frappe.get_hooks("app_include_icons"))
images += [e.get("logo") for e in frappe.get_hooks("add_to_apps_screen") if isinstance(e, dict)]
served({i for i in images if isinstance(i, str) and i.startswith("/assets/")}, "icons and logos the hooks name")

# With the site's default generator (PlutoPrint on a site created with Frappe
# v16.68 or later, Chrome on an older one). Frappe takes Chrome instead where
# PlutoPrint isn't installed; that fails here, except on a platform Frappe
# doesn't require PlutoPrint on (linux/arm64, ADR-007).
# REQ-001-D124
try:
	generator = frappe.db.get_single_value("Print Settings", "pdf_generator")
	used = resolve_pdf_generator()
	if generator == "PlutoPrint" and not any(
		r.name.lower() == "plutoprint" and (r.marker is None or r.marker.evaluate({"extra": ""}))
		for r in map(Requirement, requires("frappe"))
	):
		check(used == "chrome", f"Frappe has no {generator} on this platform and takes {used}")
	else:
		check(used == generator, f"the default PDF generator {generator} is usable (Frappe takes {used})")
	pdf = frappe.get_print("User", "Administrator", as_pdf=True)
	check(pdf[:5] == b"%PDF-", f"User Administrator printed as PDF with the default, {used} ({len(pdf)} bytes)")
except Exception as e:
	check(False, f"print as PDF with the default generator: {e!r}")

# With Chrome, which ERPNext's own print formats name, from frappe/base's
# Chromium (chromium_path, as frappe_docker's configurator sets it): without
# it, Frappe downloads a Chromium of its own into the bench at the first print.
# REQ-001-D149
try:
	pdf = frappe.get_print("User", "Administrator", as_pdf=True, pdf_generator="chrome")
	check(pdf[:5] == b"%PDF-", f"User Administrator printed as PDF with chrome ({len(pdf)} bytes)")
except Exception as e:
	check(False, f"print as PDF with chrome: {e!r}")
check(not (BENCH / "chromium").exists(), "no Chromium downloaded into the bench")

# $primary is Bootstrap's: the theme only compiles when the import of
# Bootstrap from frappe's node_modules works.
# REQ-001-D125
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

# REQ-001-D126
try:
	job = frappe.enqueue("frappe.utils.now", queue="short", enqueue_after_commit=False)

	def done():
		job.refresh()
		return job.get_status() in ("finished", "failed") and job.get_status()

	status = wait_for("background job", done, 120)
	check(status == "finished", f"background job on the short queue: {status or 'not done'}")
except Exception as e:
	check(False, f"background job: {e!r}")

# An e-invoice, both ways: a German company submits a sales invoice, its
# ZUGFeRD PDF is checked, then uploaded as a received e-invoice.
INVOICE_CUSTOMER = "Site Test Kundin GmbH"
COMPANY = "Site Test GmbH"


def insert(**values):
	return frappe.get_doc(values).insert()


def set_up_company():
	"""The setup wizard as a user runs it, and what an e-invoice needs besides.
	The code lists are the test's own: the app fetches the official ones at
	install, and the test doesn't depend on that server."""
	from frappe.desk.page.setup_wizard.setup_wizard import setup_complete

	year = datetime.now(ZoneInfo("Europe/Berlin")).year
	result = setup_complete({
		"language": "English", "country": "Germany", "timezone": "Europe/Berlin", "currency": "EUR",
		"company_name": COMPANY, "company_abbr": "ST", "chart_of_accounts": "Standard with Numbers",
		"fy_start_date": f"{year}-01-01", "fy_end_date": f"{year}-12-31", "enable_telemetry": 0,
	})
	if not frappe.db.exists("Company", COMPANY):
		raise RuntimeError(f"no company after the setup wizard: {result}")
	frappe.db.set_value("Company", COMPANY, {
		"tax_id": "DE123456789", "email": "rechnung@example.com", "phone_no": "+49 30 1234567"})
	vat = insert(doctype="Account", account_name="Site Test VAT", company=COMPANY, account_type="Tax",
		parent_account=frappe.db.get_value("Account", {"company": COMPANY, "account_type": "Tax", "is_group": 0}, "parent_account"))
	taxes = insert(doctype="Sales Taxes and Charges Template", title="Site Test 19 %", company=COMPANY,
		taxes=[{"charge_type": "On Net Total", "account_head": vat.name, "description": "VAT", "rate": 19}])
	for uri, code, doctype, name in [
		("urn:cef.eu:names:identifier:Unit", "C62", "UOM", "Nos"),
		("urn:cef.eu:names:identifier:5305", "S", taxes.doctype, taxes.name),
		("urn:cef.eu:names:identifier:Payment", "10", "Mode of Payment", "Cash"),
	]:
		code_list = insert(doctype="Code List", name=f"site-test-{code}", title=f"Site Test {code}",
			canonical_uri=uri, version="9999-site-test")
		insert(doctype="Common Code", code_list=code_list.name, common_code=code, title=f"Site Test {code}",
			applies_to=[{"link_doctype": doctype, "link_name": name}])
	settings = frappe.get_single("Haflinger Saddle Settings")
	settings.update({"default_mode_of_payment": "Cash", "refuse_without_zugferd_pdf": 1})
	settings.save()
	return taxes


def submit_invoice(taxes):
	"""A submitted sales invoice of 2 at 50.00 plus 19 %."""
	insert(doctype="Customer", customer_name=INVOICE_CUSTOMER, customer_type="Company",
		haflinger_e_invoice_profile="EN 16931")
	insert(doctype="Item", item_code="Site Test Service", item_group="Services", stock_uom="Nos", is_stock_item=0)
	addresses = [
		insert(doctype="Address", address_title=name, address_type="Billing", address_line1="Musterstraße 1",
			city="Berlin", pincode="10115", country="Germany", is_your_company_address=int(doctype == "Company"),
			links=[{"link_doctype": doctype, "link_name": name}]).name
		for doctype, name in (("Company", COMPANY), ("Customer", INVOICE_CUSTOMER))
	]
	invoice = insert(doctype="Sales Invoice", company=COMPANY, customer=INVOICE_CUSTOMER,
		company_address=addresses[0], customer_address=addresses[1], contact_email="einkauf@example.com",
		taxes_and_charges=taxes.name,
		taxes=[{"charge_type": "On Net Total", "account_head": taxes.taxes[0].account_head, "description": "VAT", "rate": 19}],
		items=[{"item_code": "Site Test Service", "qty": 2, "rate": 50}])
	invoice.submit()
	frappe.db.commit()
	return invoice.reload()


def upload(name, content):
	"""Uploads a received e-invoice as the desk does, through nginx; the name
	of its intake."""
	session = requests.Session()
	session.headers["Host"] = SITE
	session.post(f"{FRONTEND}/api/method/login", timeout=60,
		data={"usr": "Administrator", "pwd": "admin"}).raise_for_status()
	r = session.post(f"{FRONTEND}/api/method/upload_file", timeout=60,
		data={"method": "haflinger_saddle.intake.upload"}, files={"file": (name, content)})
	if not r.ok:
		raise RuntimeError(f"{r.status_code} {r.text[-500:]}")
	return r.json()["message"]


BLOCKING = {"fatal", "error", "no verdict"}
pdf = None
try:
	# REQ-001-D133
	invoice = submit_invoice(set_up_company())
	check(invoice.docstatus == 1 and invoice.grand_total == 119, f"Sales Invoice {invoice.name} submitted: {invoice.grand_total} {invoice.currency}")
	[row] = invoice.haflinger_kept_e_invoices
	kept = frappe.get_doc("File", row.file).get_content(encodings=())
	check(kept[:5] == b"%PDF-", f"its e-invoice is a PDF ({kept[:5]!r}, {len(kept)} bytes)")
	pdf = kept if kept[:5] == b"%PDF-" else None
except Exception as e:
	check(False, f"Sales Invoice with an e-invoice: {e!r}; {frappe.get_message_log()}")

if pdf:
	try:
		# REQ-001-D134
		reader = PdfReader(io.BytesIO(pdf))
		text = "".join("".join(page.extract_text().split()) for page in reader.pages)
		absent = [t for t in (invoice.name, INVOICE_CUSTOMER, "119,00") if "".join(t.split()) not in text]
		check(not absent, f"the PDF prints the invoice ({len(reader.pages)} page(s), {len(pdf)} bytes)" + (f"; not {absent}: {text[:300]!r}" if absent else ""))
		xml = extract_xml(pdf)
		read = read_invoice(xml).invoice
		check((read.number, read.buyer.name) == (invoice.name, INVOICE_CUSTOMER), f"the XML in it is the invoice's ({read.number}, {read.buyer.name})")
		# REQ-001-D135
		findings = validate(xml)
		check(is_valid(findings), f"the XML passes the official rules ({len(findings)} finding(s))" + "".join(f"; {f.rule}: {f.text}" for f in findings))
		# A wrong total, so that rules that never ran don't pass for passed.
		# REQ-001-D136
		findings = validate(xml.replace(b"119.00", b"120.00"))
		check(not is_valid(findings), f"the rules refuse a wrong total ({', '.join(sorted({str(f.rule) for f in findings}))})")
	except Exception as e:
		check(False, f"ZUGFeRD PDF: {e!r}")

	# Received: nginx takes the upload, the worker reads it and runs the rules.
	try:
		# REQ-001-D137
		intake = upload("received.pdf", pdf)

		def was_read():
			frappe.db.rollback()
			doc = frappe.get_doc("E-Invoice Intake", intake)
			return doc.status != "Received" and not doc.reading_started and doc

		doc = wait_for("e-invoice intake", was_read, 180)
		blocking = [f"{f.list}: {f.flag} {f.rule}: {f.text}" for f in doc.findings if f.flag in BLOCKING] if doc else []
		# Waiting: its buyer is no company of this site.
		check(bool(doc) and (doc.status, doc.invoice_number) == ("Waiting", invoice.name) and not blocking,
			f"the PDF uploaded as a received e-invoice is read by the worker: {doc and (doc.status, doc.invoice_number, doc.reason)}" + "".join(f"; {b}" for b in blocking))
	except Exception as e:
		check(False, f"received e-invoice: {e!r}")

frappe.destroy()
print(f"\n{len(failures)} check(s) failed" if failures else "\nall checks passed")
raise SystemExit(1 if failures else 0)

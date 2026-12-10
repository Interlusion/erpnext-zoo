#!/bin/bash
# Lists, as Markdown, the high and critical findings of a Trivy JSON report
# that have a fix: how many packages a rebuild (BENCH_BUILD) can update, and
# one row per package, version and place, the critical ones first. What brings
# a fix depends on the place: docs/guides/maintaining.md, section 3. The CVEs
# and fixed versions are in code scanning. Findings don't fail it; a report
# without Trivy's results does, so that a broken scan never reads as "nothing
# to fix". Run by scan.yml, into the run's summary.
# Usage: scripts/fixable.sh <trivy.json>
set -euo pipefail

report=${1:?usage: $0 <trivy.json>}
jq -nr '
  def cell: tostring | gsub("\\|"; "\\|") | gsub("\\s+"; " ");
  # The place a package sits in, from its path where Trivy gives one.
  def place:
    if .Class == "os-pkgs" then "Debian"
    elif .Type == "python-pkg" then "Python"
    else (.Path | capture("/apps/(?<app>[^/]+)/").app | "app \(.)")
      // (if .Path | test("/\\.nvm/") then "frappe/base (Node.js)" else .Path end)
    end;
  # A Go binary names only its modules: the file says which program it is.
  def package: if .Type == "gobinary" then "\(.Path | split("/") | last) (\(.PkgName))" else .PkgName end;
  def ids(severity): [.[] | select(.Severity == severity) | .VulnerabilityID] | unique | length;

  [inputs] as $reports
  | if ($reports | length) != 1 or ($reports[0].Results | type) != "array" or $reports[0].Results == []
    then error("no scan results in the report") else $reports[0] end
  | [.Results[] | . as $result | .Vulnerabilities[]?
      | select((.Severity == "HIGH" or .Severity == "CRITICAL") and (.FixedVersion // "") != "")
      | . + {Type: $result.Type, Class: $result.Class, Path: (.PkgPath // $result.Target // "")}
      | . + {place: place, package: package}] as $found
  | [$found | group_by([.place, .package, .InstalledVersion])[]
      | {place: .[0].place, package: .[0].package, version: .[0].InstalledVersion,
          critical: ids("CRITICAL"), high: ids("HIGH")}] as $rows
  | ([$rows[] | select(.place == "Debian" or .place == "Python")] | length) as $rebuild
  | "## High and critical vulnerabilities with a fix\n",
    if $rows == [] then "None."
    else
      "Packages: \($rows | length). A rebuild can update \($rebuild) of them (Debian, and Python where the apps allow the version); the others wait for a release of their app or of `frappe/base`.\n",
      "| Package | Installed | In | Critical | High |",
      "|:--|:--|:--|--:|--:|",
      ($rows | sort_by([-.critical, -.high, .place, .package])[]
        | "| " + ([.package, .version, .place, .critical, .high] | map(cell) | join(" | ")) + " |")
    end
' "$report"

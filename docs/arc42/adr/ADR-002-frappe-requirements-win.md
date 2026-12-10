# ADR-002: Frappe's requirements win over the apps'

| Meta | Value |
|:-----|:------|
| **Status** | Accepted |
| **Date** | 2026-12-09 |
| **Author** | loxy (drafted with Claude) |

## Context

`bench init` installs Frappe, then each app with its own dependency ranges. An app's range can move a package that Frappe pins to a version Frappe was never tested with; the install doesn't fail, `pip check` only reports it. Example: ERPNext v16 allows `holidays` 0.110, which needs `python-dateutil` 4, while Frappe requires `python-dateutil~=2.9`.

## Decision

1. **Frappe's requirements win.** Where an app's range would move a Frappe requirement, the build caps the app's dependency with a pip/uv constraint during `bench init` (none at the moment; the first, `holidays<0.110`, ended with ERPNext v16.63.0, which caps `holidays` itself). Each cap is listed in the `Containerfile` header with its reason and the condition to remove it.
2. **The smoke test checks every requirement Frappe declares** for the image's platform and fails when one isn't met.

## Alternatives Considered

### Alternative 1: Let the apps' ranges win

**Rejected because**: Frappe is tested against its own pins, the apps are not; a moved package breaks Frappe in places no app test covers.

### Alternative 2: Reinstall Frappe's versions after `bench init`

**Rejected because**: it leaves the app with a version outside its own range, silently; a constraint makes the conflict visible at install.

## Consequences

### Positive

- Frappe runs on the versions it declares; a new conflict fails the smoke test instead of a site.

### Negative

- A cap can hold an app below a version it wants; each cap needs a reason and an end.

## Reconsideration Triggers

Revisit this decision when:

1. An app needs a version of a shared package that Frappe excludes, for a fix that matters.

## Compliance

- Every cap SHALL be listed in the `Containerfile` header with its reason.
- The smoke test SHALL fail when a Frappe requirement isn't met.

## References

- [REQ-001](../../specs/req-001-bench-image.md)
- `Containerfile`, `scripts/smoke-test-image.py`

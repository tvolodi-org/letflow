# Sharpened backlog, area master (T-3927)

DOCS ONLY. Read on origin/main of 3 Dec 2026 (file:line checked by reading). Source of the rows: docs/backlog-candidates-master.md (T-3744).
Rule D-251/D-252: the core follows the books; tenant customization is the aim. Citations marked UNVERIFIED were not opened in this step; no clause numbers are invented.
Column "present/says": a scenario step says what the business sees (`says`) and checks only a value that is present on the answer (`present`); no code, no route in `says`.

Overall: three of the four rows are already DELIVERED on main (scenario files merged); only the runner option (T-3792) is still to build.

## NOTE FOR T-3767 (BP-MASTER-06, catalog load from CSV and xlsx)

1. Practice and sources: master data is loaded as a keyed, repeatable upsert with a dry run first and a per-row refusal (DAMA-DMBOK2, 2017, chapter "Reference and Master Data", UNVERIFIED chapter number; ISO 8000 series on master-data quality, part number UNVERIFIED). CSV shape: RFC 4180 (verified by name only). Workbook: ISO/IEC 29500 (Office Open XML), UNVERIFIED clause.
2. Core vs tenant: core = the generic import (dry run, upsert by external id, 200-record cap, refusal per row, identical answers for a re-load). Tenant customization = the item/unit/counterparty fields and units the tenant defines, and the files it brings. No customization point is missing.
3. Place in code: `test/uat/processes/BP-MASTER-06-catalog-load-from-files.json` (13 steps s1-s13: unit CSV, item CSV, counterparty xlsx, each dry then real, re-load unchanged, bad-unit row refused, storekeeper 403, read back, cleanup retires). Fixtures present: `test/uat/fixtures/master06-uom.csv`, `master06-items.csv`, `master06-items-bad-unit.csv`, `master06-counterparties.xlsx`. Import handler: `lib/letflow/routers/entities/record_import.ex:81` (`handle_import_records`), xlsx body `:379`. Upload step: `scripts/uat/runner.py:1920`.
4. Acceptance (already satisfied by the merged file): trial run writes nothing; real load creates the rows; same file again changes nothing; bad-unit row is refused on its row and nothing is written; storekeeper is refused.
5. Pitfalls: the row says `test/uat/chains/master.json`; that file does not exist and no BP-MASTER scenario is in any chain (only SEC-MASTER is, `test/uat/chains/rc-sec-master.json`; `check_catalog.py:398` demands chains only for SEC-*). Adding a chain file would be an error.
6. VERDICT: NEEDS A CHANGE OF THE ROW. Delivered by #5381 (commit 98911fb97, scenario status "implemented" in docs/bp/master.json). The row says "today only unit-tested"; it is not. Remaining, if any: the QA dry run (D-194 forbids it here), which belongs to the dry-run step, not a new build. Close/cancel the build task after confirming the merge.

## NOTE FOR T-3768 (BP-MASTER-07, org units, places, code tags from a file)

1. Practice and sources: as above (DAMA-DMBOK2 reference and master data; ISO 8000 UNVERIFIED part) plus loading in dependency order, parents before children (hierarchy load practice, DAMA-DMBOK2, UNVERIFIED section).
2. Core vs tenant: core = the owning module's own create rule for each row (the import does not bypass it), refusal of an unknown parent, idempotent re-load. Tenant = which sites, units, places and tags it loads (its own files and codes).
3. Place in code: `test/uat/processes/BP-MASTER-07-load-org-places-codes-from-file.json` (12 steps: unit file dry, real, unchanged, unknown site refused, places, tags CSV, assignment, same again, unknown place refused, storekeeper 403). Fixture present: `test/uat/fixtures/master07_code_tags.csv`.
4. Acceptance (satisfied): the load order is respected; a repeat is unchanged; both refusals (unknown site, unknown place) leave nothing written; storekeeper 403.
5. Pitfalls: same chain-file claim as T-3767 is wrong (no chain for BP-MASTER). The row's "134 places" is a Client 1 fact not read in this step: UNVERIFIED, do not put a count in a scenario.
6. VERDICT: NEEDS A CHANGE OF THE ROW. Delivered by #5374 (commit 45ee7a1aa); no build left.

## NOTE FOR T-3769 (BP-MASTER-15, import limits: malformed CSV, unreadable and oversized xlsx)

1. Practice and sources: uploaded files are validated for size, type and structure before processing and a decompression bomb is refused (OWASP ASVS, file upload requirements, UNVERIFIED version and numbers; CWE-409, improper handling of highly compressed data, UNVERIFIED wording). Decision 0077 D2-D5 and REQ-557, REQ-650, REQ-651 are the product's own source (named in the scenario text; not re-opened here).
2. Core vs tenant: all core and fixed. The refusals are a security limit; a tenant must not change them. No customization point, and none should be made. This is the stated deviation: no tenant option, because a tenant-set limit would reopen the bomb risk.
3. Place in code: `test/uat/processes/BP-MASTER-15-import-limits.json` steps s8-s13 hold the file cases; fixtures present: `import-limits-malformed.csv`, `import-limits-unknown-header.csv`, `import-limits-unreadable.xlsx`, `import-limits-oversized.xlsx`. Refusal texts: `record_import.ex:70-77` (`xlsx_unreadable`, `xlsx_too_large`, `xlsx_unknown_header` and others), returned as 422 at `:286`, `:302`.
4. Acceptance (satisfied): each bad file is refused with its fixed reason before any record is processed; nothing is written, so no cleanup; the storekeeper is refused with the same detail before conversion (s12, s13).
5. Pitfalls: the oversized fixture is an archive that expands past the cap, so it must be tiny on disk; keep it so. Compare refusal text only against `@xlsx_refusal_details` (the literal strings above).
6. VERDICT: NEEDS A CHANGE OF THE ROW. Delivered by #5378 (commit d0ee58ecf); docs/bp/master.json still lists BP-MASTER-15 as "partial" although its gap note says the file cases are scripted in s8-s13: the map owner may lift it to "implemented" after the QA dry run. No build left.

## NOTE FOR T-3792 (BP-MASTER-14, runner step option: forged or expired bearer, unknown host)

1. Practice and sources: a bearer token that fails validation is answered 401 with the invalid-token error (RFC 6750, section 3.1, UNVERIFIED clause number); JWT validation rules (RFC 7519, section 7.2, UNVERIFIED); authentication failure handling in OWASP ASVS (UNVERIFIED numbers). The product's own proof: `test/letflow/plugs/auth_outage_test.exs:187` ("a really invalid token stays 401: unknown realm, and not a JWT at all").
2. Core vs tenant: runner (test tool) work, core only; no tenant customization point. The runner, not the product, gains a step option.
3. Place in code: `scripts/uat/runner.py:1257` (`request`): today a call is signed only with a saved session secret (`bearer`, `:1262-1268`) or the actor's own valid token (`:1285`); `credential keywords` are built at `:1941-1960` and the retry on 401 (`_refresh_session`, `:1275`, defined `:2248`) must NOT fire for a forged token, or the forgery is silently replaced by a good one. Key list for the step shape: `scripts/uat/check_processes.py` (add the key there and in `scripts/uat/README.md`). Scenario to extend: `test/uat/processes/BP-MASTER-14-no-credential-refused.json` (4 anonymous steps today; description already names the gap).
4. Acceptance: (a) a step with a forged-token option (kinds: not a JWT, a well-formed token with a wrong signature, an expired token) is sent with that value and the actor's own login is not used; (b) the answer 401 is expected and the token value is registered as a secret and never logged; (c) an unknown host option sends the call to a host the preflight has not listed and expects a refusal; (d) the 401 retry is off for these steps; (e) unit tests in `scripts/uat/tests/` (no model, no network) for each kind plus check_processes accepting and rejecting the key.
5. Refusal cases: a forged option on a step with no `expect_refused` is rejected by check_processes; the option on an `/admin/v1/` step is rejected. Pitfalls: do not mint a real token (INV-4, nothing real in logs); an "expired" token must be built locally with a past `exp`, not obtained; no route is added so the route-scope table and G11 inventory do not move; a QA run is not part of this change (D-194), the scenario step is added as `planned` until the runner merges.
6. VERDICT: READY. One correction to the row: files are `scripts/uat/runner.py` (`:1257-1287` is `request`, not 1265-1287 only), plus `check_processes.py` and the README, and the scenario file; size ~200 is plausible.

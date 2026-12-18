# Cross-check of docs/bp/backlog-sharpened-master.md (T-4013)

DOCS ONLY. Read on origin/main of 4 Dec 2026 with `git show` / `git grep` (no clone, nothing run on QA, D-194).
Reviewed: the master page (4 notes: T-3767, T-3768, T-3769, T-3792) against the other nine `backlog-sharpened-*.md`
pages (assets, designer, exam, maintenance, mes, platform, procurement, stock, tenant-admin).
Rule D-251/D-252: core as in the books, tenant customization preferred, two recognised sources, UNVERIFIED marked, no invented clauses.

## 1. Sources: do they exist, and are they cited the same way?

| Source on the master page | Check | Result |
|---|---|---|
| DAMA-DMBOK2 (2017) "Reference and Master Data" | named, chapter number marked UNVERIFIED | OK. T-3767 gives title+year, T-3768 says only "DAMA-DMBOK2 reference and master data" and "UNVERIFIED section": same source, two citation forms. Use the T-3767 form (title, year, chapter, UNVERIFIED) in both. |
| ISO 8000 series | part number UNVERIFIED | OK (marked). No other page cites ISO 8000; the stock page cites ISO 80000-1 (a different standard). Do not conflate the two. |
| RFC 4180 | "verified by name only" | Wording differs from every other page (they say UNVERIFIED). Change to "RFC 4180, UNVERIFIED section", same as the rest. |
| ISO/IEC 29500 | UNVERIFIED clause | OK. |
| OWASP ASVS (T-3769, T-3792) | "UNVERIFIED version and numbers" | Other areas say "ASVS 4.0, V4 / V12, UNVERIFIED". Master gives no version. Align: "OWASP ASVS 4.0, file upload chapter (V12), UNVERIFIED numbers". |
| CWE-409 | wording UNVERIFIED | OK, nobody else cites it. |
| RFC 6750 s.3.1, RFC 7519 s.7.2 | clause numbers UNVERIFIED | OK, marked. Only one source family (RFC) plus ASVS: two recognised sources, as D-251 asks. |
| Decision 0077 D2-D5, REQ-557, REQ-650, REQ-651 | "not re-opened here" | Fails the rule "every citation read by the writer". Not checked by this review either beyond the next line; the page itself says it did not open them. Mark them UNVERIFIED in the page, or open them before the T-3769 note is trusted. |
| `test/letflow/plugs/auth_outage_test.exs` | read | EXISTS: `test "a really invalid token stays 401: unknown realm, and not a JWT at all" do`. OK. |
| Commits 98911fb97, 45ee7a1aa, d0ee58ecf | read | EXIST, titles match (#5381 load from CSV/xlsx, #5374 load org/places/tags, #5378 import-limits gap). OK. |

UNVERIFIED count per page (grep -c lines): master 6, exam 6, designer 7, platform 7, procurement 8, maintenance 9,
mes 11, stock 14, tenant-admin 15, assets 17. Master is on the low side because three of four notes are scenario-only.

## 2. CORE vs TENANT CUSTOMIZATION: one rule across areas?

The rule used elsewhere (stock, assets): "Core: the engine rule or state list. Tenant: the setting, list, field or file the tenant owns", and a note that a tenant knob is deliberately absent where it would weaken isolation or a security limit.

Inconsistencies found:

1. **T-3767: "No customization point is missing."** Too strong against the rest of the set, where an absence is named and justified. Corrected text: "Tenant customization = the units, item fields and counterparty fields the tenant defines and the files it brings. Not tenant-settable (stated deviation): the 200-record cap and the dry-run rule, because a tenant-set cap reopens the upload-size risk." (The 200 cap is cited on the page without a file:line; mark it "UNVERIFIED place" or give the line.)
2. **T-3768:** names which sites, units, places and tags are loaded; good, matches the rest. Missing: say that the order of load (parents first) is core and not configurable. Add one clause.
3. **T-3769:** "all core and fixed" with a stated reason is the same pattern as stock/tenant-admin isolation notes. Consistent. OK.
4. **T-3792:** "runner work, core only". Same wording class as the stock page ("All core (runner tooling)"). Consistent.
5. **Chain registration, across pages (real conflict).** Master T-3767 point 5 says no BP-MASTER file is in any chain and `scripts/uat/check_catalog.py` demands chains only for SEC-*. I confirmed: `test/uat/chains/` holds rc-bp-assets, rc-bp-procurement, rc-bp-stock-assets, rc-maintenance, rc-platform, rc-stock-documents, rc-sec-*, rc-sss; no BP-MASTER entry and no `master.json`; `scripts/uat/check_catalog.py` is the SEC check (docstring "Every test/uat/processes/SEC-*.json is listed exactly once"). But the assets page (line 112) says "`check_catalog.py` needs every new process in a chain", and the stock page (line 9) says a scenario file "is registered in a chain" as a standing pitfall. One of the two readings is wrong for BP-*: the master reading matches the function I read. The assets and stock pages should name the check line they rely on or say "SEC only; BP by area habit". Not settled here for assets/stock (their scope is another review); flagged for the validator.

## 3. file:line places on origin/main

| Cited place | On origin/main now | Verdict |
|---|---|---|
| `lib/letflow/routers/entities/record_import.ex` `handle_import_records` | line 81 is `def handle_import_records(conn, entity_type) do` | OK |
| `lib/letflow/routers/entities/record_import.ex` xlsx body | line 379 `defp xlsx_body(conn, entity_type, access, prefix) do` | OK |
| `lib/letflow/routers/entities/record_import.ex` refusal details | map opens at 70 (`@xlsx_refusal_details %{`), closes at 77; `@xlsx_refusals Map.keys(...)` is line 78 | OK |
| `lib/letflow/routers/entities/record_import.ex` 422 | 286 is `{:error, reason} when reason in @xlsx_refusals ->`; 302 is `def refuse_xlsx(conn, {:error, reason})` | OK (the page says "returned as 422 at"; both lines are the refusal branches, the 422 call is in the body below them). |
| `scripts/uat/runner.py` upload step | line 1920 is the `_page_through` dispatch; the upload branch `if "upload" in do:` is **1923** | MOVED +3 |
| `scripts/uat/runner.py` `request` | 1257 is `def token_for`; `def request` is **1260** (to 1290 and on) | MOVED +3 |
| `scripts/uat/runner.py` session bearer | the bearer branch is **1265-1281**; 1262-1263 is the docstring | MOVED / wrong span |
| `scripts/uat/runner.py` "actor's own valid token" | 1285 is the `http_as` check `if not self.old_base_url:`; the own-token path comes after the `http_as` branch (below 1290) | WRONG: the actor's own token is not at 1285. Cite the line read after the `ANONYMOUS_ACTOR` branch (opens ~1290), or drop the line. |
| `scripts/uat/runner.py` retry on 401 | the retry is **1276** (`if result[0] == 401 and self._refresh_session(bearer):`) | MOVED +1 |
| `scripts/uat/runner.py` `_refresh_session` definition | definition is **2251** | MOVED +3 |
| `scripts/uat/runner.py` credential keywords | docstring of the helper starts at **1944** ("The credential keywords of a step") | MOVED +3 |
| `scripts/uat/check_catalog.py` | SEC chain function (docstring at 398) | OK |
| scenario/fixture paths (4 scenario files, 5 fixtures, 4 import-limits fixtures) | all in `ls-tree origin/main` | OK |
| `test/uat/chains/master.json` | not present (the row's claim is false, the page's pitfall is right) | OK |
| `docs/bp/master.json` status | BP-MASTER-06 implemented, -07 implemented, -14 partial, -15 partial | matches the page |

Summary: 6 of the 7 `runner.py` places moved by 1-3 lines (a recent commit shifted them); the seventh () does not point at what is claimed. The Elixir places are all current.

## 4. Verdict per item: do I agree?

**T-3767 (BP-MASTER-06): agree, NEEDS A CHANGE OF THE ROW.** Scenario file and four fixtures exist; map status "implemented". Corrected text for the page's point 3: "Upload step: `scripts/uat/runner.py`." and for point 2 the customization text of 2.1 above. Close the build task only after the merge is confirmed, as the page says.

**T-3768 (BP-MASTER-07): agree, NEEDS A CHANGE OF THE ROW.** File and `master07_code_tags.csv` exist, status "implemented". Add the "load order not configurable" clause. The "134 places" number correctly stays out.

**T-3769 (BP-MASTER-15): agree, NEEDS A CHANGE OF THE ROW; one correction.** The page says "the map owner may lift it to implemented after the QA dry run". That conflicts with the rule on this page's own side: status "implemented" only when code and a test exist; the scenario file exists, the dry run is the gate step, not a build. Corrected text: "Status stays `partial` until the dry-run step passes; this is the validator's call, not the map owner's." Also open decision 0077 and REQ-557/650/651 before claiming "satisfied" (see section 1).

**T-3792 (BP-MASTER-14): agree, READY, with corrections.**
- Correct the places as in section 3 (`request` 1260, retry 1276, `_refresh_session` 2251, credential keywords 1944; drop ). The page's own correction ("1257-1287 is `request`") is itself wrong: 1257-1259 is `token_for`, and `request` starts at 1260.
- Acceptance (b) "the token value is registered as a secret and never logged": the runner already masks by key name (`SECRET_KEY`, `scripts/uat/runner.py`); say whether the forged value goes through that mask or the secret registry, otherwise the test (e) cannot be written. Add as a sixth criterion: "a forged-token step is refused by check_processes unless its answer expectation is 401".
- `check_processes.py` and `scripts/uat/README.md` exist as named; I found no `forged`/`expired` key in `check_processes.py`, so the gap on the page is real.
- The page says the scenario step is added "as planned until the runner merges": agreed; the scenario file has 5 `id` fields today versus "4 anonymous steps" in the page: recount before the build, the figure is not an anchor.

## 5. Residual risks for the validator

- All RFC, ASVS, ISO, DAMA clause numbers on the page stay UNVERIFIED; I opened none of them (no network use in this step).
- The sorted-by-name/position pin rule of the domain skill does not apply to this page.
- Sibling pages were checked here only for source form, the core/tenant rule and the chain claim; their own file:line places belong to their own reviews.

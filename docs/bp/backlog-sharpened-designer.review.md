# BA cross-check of `backlog-sharpened-designer.md` (T-4015)

Docs only; nothing run on QA. Product read through `git show origin/main:<path>` (the revision of 4 Dec 2026, the page itself read `161d00f3f`). Page under review: `docs/bp/backlog-sharpened-designer.md` (6 sections: T-3786, T-3787, T-3763, T-3764, T-3815, T-3828). Compared with the nine other `docs/bp/backlog-sharpened-*.md` pages (header lines, `Core vs tenant` lines, `UNVERIFIED` marks, verdict lines). Rule: D-251/D-252.

Result in one line: the verdicts stand (5 of 6 agreed, one with a corrected text); **8 code places are wrong or moved**, **3 cross-area inconsistencies**, **0 invented clause numbers**.

---

## 1. Sources: do they exist, are they cited the same way?

| Check | Finding |
|---|---|
| Source of the rows | The page says `docs/backlog-candidates-designer.md` (T-3746) is not on main and the rows came with the task text. The exam, maintenance, master and mes pages say the same of their candidates file (T-3745, T-3743, T-3744, T-3750). Same form. OK. |
| UNVERIFIED mark | Used for every book or standard the session did not open (Quartz, Nygard, WCAG 2.2, ISO 9241-110, Hohpe/Woolf pages, ASVS chapters, Fowler chapter numbers, ISO 29119-3). Same convention as the other pages (7 marks here, 6 to 17 elsewhere). No clause number is invented. OK. |
| Two sources per item | T-3786: Quartz + Nygard (two), plus WCAG/9241 for the screen. T-3787: **one** source (Hohpe/Woolf) and a negative note about ISO/IEC 19510. D-252 asks for at least two recognised sources. **Fix:** add a second one, for example a data-mapping / schema-mapping source the writer can name only as UNVERIFIED, or state "second source not found" in the page. T-3828: Fowler + Feathers (two). T-3815: OWASP ASVS + the product's INV-3/INV-9 (a local source, not a recognised one); a second recognised source is missing (for example OWASP Top 10 API4/API7 as the tenant-admin page uses; UNVERIFIED). T-3763/T-3764: only a "UNVERIFIED" ISO 29119-3 line; the other pages that are tests only (platform, procurement, master) say "no standard needed" or also name one. |
| Citation form | Designer cites books as "Author, *Title*, edition, chapter UNVERIFIED". The tenant-admin and stock pages cite ASVS/API Top 10 with the version and the word UNVERIFIED after the chapter. The two forms are the same in substance; keep. |
| Cited requirement / merge ids | `#5379` = `c46eed5b0`, `#5375` = `e4142096f`, `#5400` = `4af9d2a40` all exist in `git log origin/main` with the titles the page implies. OK. |
| Cited scenario files | All eight (04, 05, 07, 08, 09, 10, 11, 15) and `SEC-DESIGNER-07/08/09` exist; step counts 5/3/9/5/4/5/8/6 are right (counted from the JSON). OK. |

## 2. CORE vs TENANT split: one rule across areas?

The rule used by the other pages: core = the behaviour of the books; tenant = data or a setting the tenant already owns; a deviation is stated.

1. **Tests-only items.** Designer writes "Not applicable (tests)". Platform: "No customization point"; procurement: "none; tests only"; master: "runner (test tool) work, core only; no tenant customization point". **Inconsistent wording.** Corrected text for T-3763, T-3764, T-3815 (SEC part) and T-3828: "Core only: test work, no tenant customization point." For T-3828 (a refactoring) the same, and add "no deviation from D-251/D-252".
2. **T-3786 option list.** "Options: (a) customization point, none; … (b) a module setting, no; (c) a core change". Other pages (mes, tenant-admin) state a gap as "Deviation stated (D-252): …" and then one recommendation. Corrected text: "**Deviation stated (D-252):** the core schedule is minutes from a UTC anchor (`lib/letflow/scheduled_jobs/schedule.ex:5-6`, moduledoc line "slot `k` is `anchor + k * interval_minutes * 60 s`"); a calendar rule (monthly) is not a tenant setting and not expressible. Recommendation: the screen ships with minutes; a calendar rule is a separate core requirement for the owner." One recommendation, not three options.
3. **Tenant-owned field named as customization.** T-3786 lists "the interval" and "the scope node" as tenant customization: both are fields of the job record (data), not a customization point of the core. Keep, but say "data of the record" (as the exam and master pages do for audience kind and import fields).
4. T-3787: "No deviation from the rule" — agreed; the mapping rules are tenant data, the 100-rule cap is a core limit (`lib/letflow/integration_mappings.ex:48`, `@max_rules 100`, enforced at `:106`). State the cap as CORE (a limit a tenant must not change), as the master page does for its refusals.

## 3. Places in the code (each opened on origin/main)

| Claim of the page | State on origin/main | Verdict |
|---|---|---|
| `scheduled_jobs/schedule.ex:5-6` interval in minutes from UTC anchor | moduledoc lines 5-6: "anchor (a UTC DateTime) and an interval_minutes" | OK |
| `routers/scheduled_jobs.ex` list `:57`, GET id `:62`, POST `:66`, PATCH `:75`, enable `:89`, disable `:100` | `authz_get "/"` 57, `authz_get "/:id"` 62, `authz_post "/"` 66, `authz_patch "/:id"` 75, `authz_post "/:id/enable"` 89, `authz_post "/:id/disable"` 100 | OK |
| flag off = 404, `scheduled_jobs.ex:54` | line 54: `if ScheduledJobs.enabled?(), do: super(conn, opts), else: Response.not_found(conn)` | OK |
| `config/config.exs:187` | `config :letflow, :scheduled_jobs, enabled: false` with the comment that routes answer 404 while off, lines 183-188 | OK (the comment block starts at 184) |
| create/enable refusals `scheduled_jobs.ex:30-40` | moduledoc "Create and enable" lines 30-40, text matches | OK |
| web has no client; only `web/src/dev/harness/navRoleAccess.ts:11` | grep `ScheduledJobs` in `web/src`: only that line | OK |
| `router.tsx:212` pattern | line 212 is the `dlq` route; correct as a pattern | OK |
| `AppShell.tsx:71` | the file is `web/src/components/layout/AppShell.tsx`, line 71 is the `/dlq` nav entry | **path incomplete**: write the full path |
| `navMessages.ts` en :33, ru :96, kk :159 | `web/src/components/layout/navMessages.ts` lines 33/96/159 are the `/dlq` entries | **path incomplete** (directory missing); lines OK |
| `navRoleWalk.test.tsx:72` `admin: 48` | `web/src/components/layout/__tests__/navRoleWalk.test.tsx:72` `EXPECTED_COUNT ... admin: 48` | **path incomplete**; line OK |
| `routers/integration_mappings.ex` POST `:5`, list `:12`, GET id `:17`, PUT `:24`, DELETE `:36` | `authz_post "/"` **24**, `authz_get "/"` **31**, `authz_get "/:id"` **36**, `authz_put "/:id"` **43**, `authz_delete "/:id"` **55** | **MOVED**: all five lines are wrong (the page took the module's older layout). Corrected: 24, 31, 36, 43, 55 |
| `integration_mappings.ex:48` `@max_rules 100` | line 48 `@max_rules 100`, check at 106 | OK |
| `designer.json:648,712,778`, `:849,907,1292` | these are the `scenario` lines of BP-07/08/09/10/11/15 | OK |
| `designer.json:2079/2131/2208` for BP-29/30/SEC-07 | the `scenario` lines are 2081, 2133, 2210; the entries begin at 2028 (BP-29) and 2086 (BP-30) | **off by 2**: write 2081, 2133, 2210 |
| `designer.json:2213-2246` BP-32 `scenario: null`, planned | entry `BP-DESIGNER-32` at 2215; `scenario: null` at 2246; `security_status` "planned: a kill-switch step would stop other sessions' scripts…" | OK (range 2215-2250, not 2213) |
| `scripts/uat/README.md:222` "multipart `upload` step kind exists" | line 222 is the `http_as: shared_access` paragraph; the `upload` kind is named at line 138 (list of step kinds) | **WRONG line**: use `:138` |
| `DefinitionEditorPage.tsx` 1322 lines | **1263** lines on origin/main | **WRONG**: 1263 |
| "`export default function` from `:90`" | `:81` | **MOVED** |
| "render at `:790`" | `return (` at `:781`; the view switch is used at `:826` | **MOVED** |
| "~40 `useState` (`:103-199`) and a second block at `:693`" | 39 `useState` calls; a second state block at `:695` (`nodeValidationTrigger`) | count ≈ OK; `:693` → `:695` |
| `DefinitionViewSwitch` `:54`, `:176-177` | imported at `:46`; used at `:826` | **WRONG lines** (the page may have read another revision) |
| "8 `DefinitionEditorPage.*.test.tsx`" | 8 files: diagram, diagramEdit, guide, promote, readOnly, registerTenant, releaseCheck, versions | OK (the "1735 lines" total not re-counted here) |
| "repo size limit not found" | grep of `web/tests/guards` for a line limit: no hit | agreed; stays UNVERIFIED |

Moved/wrong: the five integration-mappings lines, `README.md:222`, the three `designer.json` lines (2 off), and the editor's size, function, render and switch lines. Everything else holds.

## 4. Verdicts: agree or not

| Item | Page verdict | Mine | Corrected text where I disagree |
|---|---|---|---|
| T-3786 scheduled jobs screen | NEEDS A CHANGE OF THE ROW | **Agree**, with a better reason | Row text should read: "The screen lists, creates, edits, enables and disables jobs; while the platform flag is off the whole route answers 404, so the screen shows one neutral 'not available' state (it cannot tell off from absent or no permission); the interval is in minutes only (a monthly rule is a separate core requirement)." Acceptance (c): a 403 `api_token_not_allowed`, a 403 `forbidden` and a 422 `invalid_scope_node` show the server's reason and store nothing — name the three refusals, the page names only two. |
| T-3787 mappings screen | READY | **Agree**, after the second source and the corrected lines | Add to acceptance: the delete 409 text is read from the handler before the label is written (do not paraphrase). |
| T-3763 scenarios 07/08/09 | NEEDS A CHANGE (delivered) | **Agree** | Evidence is right: #5379 `c46eed5b0`, 5/3/9 steps, map entries. Row text: "delivered — close with the merge evidence." |
| T-3764 scenarios 10/11/15 | NEEDS A CHANGE (delivered) | **Agree** | #5375 `e4142096f`, 5/4/5 steps. |
| T-3815 scenarios 04/05/29/30/32 | NEEDS A CHANGE | **Agree** | One addition: BP-DESIGNER-13 already walks the read of the script policy and the refusal of the storekeeper (`designer.json` BP-32 `gaps`); the remainder is only the switch itself on a disposable tenant. Re-scope title: "BP-DESIGNER-32: kill-switch walk on a disposable tenant (needs the tenant first)". |
| T-3828 split `DefinitionEditorPage.tsx` | NEEDS A CHANGE | **Agree** | Row text: "1263 lines; split by concern (header/save bar, promote modal, release-check panel, view-switch body); no tabs exist; 8 test files unedited as characterization tests; the size limit is not defined in `web/tests/guards`: the row must name the target number itself." |

## 5. Cross-area inconsistencies to fix (names only; other pages are not edited here)

1. Tests-only items: four different phrasings of "no customization point" (section 2, point 1). Proposed single text above.
2. Verdict vocabulary: designer, stock, assets use "READY" / "NEEDS A CHANGE OF THE ROW"; stock writes `VERDICT:` as a line, designer `**Verdict:**`. Cosmetic; one form should be chosen (`**Verdict:**`).
3. Path form: designer cites web files without the directory (`AppShell.tsx:71`, `navMessages.ts`, `navRoleWalk.test.tsx`); procurement and maintenance cite full repo paths. Use full paths everywhere.
4. Header: only designer carries the paragraph "Main is red on `check_catalog.py`…" (uncovered `stock_receive_inspect/*` steps). I did not re-run `check_catalog.py` (no QA, docs only); the claim is unchecked and may be stale after the last merges. Either every page states the state of main with the date or none does.

## 6. What this review did not do

Did not run any script; did not re-count the 1735 test lines; did not open the books (all UNVERIFIED marks stay). Clause numbers: none added.

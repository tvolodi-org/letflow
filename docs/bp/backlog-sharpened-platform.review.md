<!-- BA cross-check of docs/bp/backlog-sharpened-platform.md (T-4016, 4 Dec 2026). DOCS ONLY: nothing run on QA, no product clone.
     Code read with `git show origin/main:<path>` of the product checkout (fetched 4 Dec 2026). Compared with the other nine
     docs/bp/backlog-sharpened-*.md. Citation rule D-251/D-252: UNVERIFIED stays marked, no clause number invented. -->

# Review of the sharpened backlog page: area platform

Result in one line: the page is mostly right, but **one more row is already delivered (T-3774)**, one cited source ("D-242") has no
origin in the tree, three code places moved or are wrong, and the page itself calls two verdicts "READY" that need a change.

## 1. Sources: are they cited the same way across areas?

| Check | Platform page | Other areas | Finding |
|---|---|---|---|
| UNVERIFIED marker | 7 uses; every book/RFC chapter marked | assets 17, stock 14, tenant-admin 15, mes 11, maintenance 9, designer 7, exam 6, master 6, procurement 8 | Same practice. Consistent. |
| Two recognised sources per item | T-3801: Dumas 2018 + Beyer SRE 2016 (+ PostgreSQL manual). T-3802: Dumas + the team's own design-system skill; the page says a second external source was not opened | assets cites IAS 16 / IAS 38 / ISO 55001 once for the module; stock, mes cite per module | **Gap, not a contradiction.** T-3802 and T-3772 (Testing Library + Meszaros, both UNVERIFIED) and T-3774 (Meszaros + Fowler, UNVERIFIED) cite two sources, but T-3802's second source is an internal file, which the standing rule does not count. Say "one recognised source" for T-3802; the page already half-says it. |
| Source cited once per module vs per item | per item | assets, stock, mes: once at the head of the page; tenant-admin: per item | **Inconsistent form across areas** (not wrong). Platform and tenant-admin repeat per item, the rest cite once. Pick one; per item is safer for a writer who reads one note. |
| Sources file for the page | final section "Sources not opened" | no other area has that section; they keep it in the header | Harmless; keep. |
| Origin of the input page | says "The BA page read an older tree" | assets, designer, procurement say the BA input page is **not on main** (`ls` finds no such file) | **Platform does not say whether `docs/backlog-candidates-platform.md` exists.** Add one line, as the other areas did. |
| Decision "D-242" (named in T-3801 verdict 7: "needs the PM word of D-242 named in `depends:`") | cited as a source | `git grep -n "D-242" origin/main -- docs` finds only the platform page itself | **Unsourced.** Rule: a rule you cannot trace is an assumption. Either quote where D-242 is written (the task text, if it came from there) or delete the clause. I could not trace it. |
| "Beyer et al. SRE 2016 chapter on monitoring" | chapter UNVERIFIED | same book is not cited elsewhere | OK, marked. (The "four golden signals"/percentile advice is in the SRE book's monitoring chapter; I did not open the text either, so the mark stays.) |

## 2. CORE vs TENANT split: one rule across areas?

The rule of the other nine pages: CORE = the behaviour of the books, TENANT = a named customization point (setting, template, process
definition); a deviation states the three options (customization point / module setting / core change).

| Item | Platform page says | Inconsistency |
|---|---|---|
| T-3801 | window length "is a request parameter, not a setting"; working calendar "a tenant setting later" | **Differs from the rule.** In assets/stock/mes a tenant-varying value is a tenant setting with a default. Here a window cap (point 5, "a window above a stated cap: 422") has no stated value and no owner. The cap is a platform constant; the default 30 days is the only tenant-bendable value. Write: "default 30 days, cap N days, N a core constant; a tenant setting is a later slice". N is not in the source: state it as a UAT assumption. |
| T-3802 | "TENANT: nothing in this slice" | Consistent with exam/maintenance ("all core"). Fine. |
| T-3770 | "CORE only, no customization point and none is wanted" | Consistent with maintenance ("all core"). Fine. |
| T-3772 | "Not a module feature, no customization point" | Fine. |
| T-3774 | CORE of the runner; the allow-list is the customization point exercised | Good, and the clearest statement of the rule among the pages. |
| Delivered table | no split | Fine. |

Cross-area difference to name: tenant-admin and mes write the split as "Tenant: <named setting>"; platform writes "TENANT: the
window is a parameter". A request parameter is not a customization point. Fix T-3801 as above.

## 3. Code places: do they still exist on origin/main?

Read on origin/main (4 Dec 2026). **Exists as cited:** `lib/letflow/event_store/instance_projection.ex`; `lib/letflow/engine/metrics_counts.ex`;
`router.ex` (`forward("/metrics", to: Letflow.Routers.MetricsExposition)`); `routers/metrics.ex` absent (only `metrics_exposition.ex`);
`web/src/router.tsx::admin/print-templates -> PrintTemplatesPage` (`admin/metrics`); `web/src/pages/admin/event-retention/EventRetentionPage.tsx`; `lib/letflow/routers/tenants.ex::DELETE /api/v1/tenants/:slug/hostname`;
`lib/letflow/definitions/promotion.ex`; `lib/letflow/definitions/promotion_plan.ex`; `lib/letflow/tenant_provisioning.ex`; `lib/letflow/routers/promotions.ex::GET /api/v1/promotions`; `lib/letflow/routers/tenants.ex::POST /api/v1/tenants/:slug/first-admin/reset`
(`render_promote(conn, {:error, :source_definition_missing})`); `scripts/uat/check_processes.py`; `scripts/uat/check_catalog.py`;
`scripts/uat/runner.py`; `BP-PLATFORM-14...json`; `BP-PLATFORM-24...json`; `test/uat/chains/rc-platform.json`; `BP-PLATFORM-06...json`.

**Moved or wrong:**
1. `scripts/uat/runner.py` is cited as `_wait_mail` dispatch. Line 1897 is the `wait_task` dispatch; `wait_mail` is  and the new
   `assert_no_mail` dispatch is ; the methods are `_wait_mail :2737`, `_assert_no_mail :2766`.
2. `scripts/uat/runner.py` is cited for `mask_mail_recipient`: it is .  (`trap_problem`) starts at 895, ok.
3. `tenants.ex:~835` for `render_promote` is . Within tolerance (tilde), correct it.
4. `scripts/uat/check_processes.py`: the call exists, already calls it with kind `"assert_no_mail"` (see 4).
5. The page says `scripts/uat/check_catalog.py` carries "a named exemption list; BP-PLATFORM-02 is the one exemption": the comment at
    says "the two files below" while the page says one. Unchanged by me; re-count `PLATFORM_CHAIN_EXEMPT` when you close T-3773.

## 4. Verdict per item: do I agree?

| Item | Page verdict | My verdict |
|---|---|---|
| T-3771, T-3773, T-3803 | delivered, close | **Agree.** Evidence checked: `scripts/uat/check_processes.py`; `scripts/uat/check_catalog.py`; `test/uat/chains/rc-platform.json`. |
| T-3804 | delivered but `blocked_by` stays | **Agree** (files carry `bearer_env`; `BP-PLATFORM-06` line 18 is still `blocked_by: qa-provisioner-config`). |
| T-3801 | NEEDS A CHANGE (router file wrong) | **Agree, with more changes:** the "D-242" clause is unsourced (section 1); the window cap has no value; an exclusion of cancelled/error instances needs a source, see below. |
| T-3802 | READY after T-3801 | **Agree**, but note the second source is internal (section 1). |
| T-3770 | NEEDS A CHANGE (tenants.ex, not promotions.ex) | **Agree.** Also: `blocked_by` at `BP-PLATFORM-14...json` says "the read of the missing schema raises"; the page correctly keeps it as "probable", the red-proof test must show it. |
| T-3772 | READY | **Agree**, one correction: acceptance (c) says "a start answered 409"; `useEventRetention.ts` has no `409` literal (grep of the file finds only `status` of the retirement). Keep the page's own instruction "read the start hook's error path first" and drop the number 409 from the acceptance line. |
| **T-3774** | **READY** | **DISAGREE. Already delivered.** `git log origin/main --grep "no mail"` finds `7cbbeebed feat(platform): RUNNER: a step type that asserts that NO mail went out ... (#5403)`; `scripts/uat/runner.py` lists `assert_no_mail` in `DO_KINDS` implements it, `scripts/uat/check_processes.py` checks it, tests in `scripts/uat/tests/test_wait_mail.py` and `test_bp_platform_24.py`, and `BP-PLATFORM-24...json` uses it. The page's "file assumption runner.py (assumed) is confirmed" is true but the step already exists. |

### Corrected text

**T-3774 (replace the whole note's verdict and point 3):**

> 3. Place in the code. Already on main: `scripts/uat/runner.py` (`DO_KINDS` has `assert_no_mail`), dispatch , method `_assert_no_mail :2766`, static check `scripts/uat/check_processes.py`, scenario use `test/uat/processes/BP-PLATFORM-24-definition-drives-execution.json`, tests `scripts/uat/tests/test_wait_mail.py`, `test_bp_platform_24.py`.
> 7. **Verdict: NEEDS A CHANGE OF THE ROW - delivered by #5403 (`7cbbeebed`); close it with a `confirm` task.** Check before closing: acceptance (e) of the old row (a positive control in an earlier step of BP-PLATFORM-24) holds in the file; if it does not, that one step is the remainder.

**T-3801 point 2 (replace the TENANT sentence):**

> TENANT: none in the first slice. The window defaults to 30 days and is capped by a core constant (value: UAT assumption, to be confirmed by the process owner); a per-tenant window setting and a working calendar are later slices, each a tenant setting.

**T-3801 point 7 (replace):**

> 7. **Verdict: NEEDS A CHANGE OF THE ROW.** The router file is wrong (see 3). Remove the clause about the PM word "D-242": it has no source in the tree. Name the window cap as a UAT assumption.

**T-3801 point 2 (the cancelled/error exclusion):** keep it, but mark it "UAT assumption": Dumas et al. is cited for "cycle time = start to end"; the choice to leave cancelled and error instances out of the median is the page's own reading, not a quoted rule.

**T-3772 point 4(c) (replace):**

> (c) A start refused by the server shows the error state through the page's `classifyError`, not a crash; read the start hook's error path first and assert the statuses `classifyError` really maps.

**Section "Items 5 to 9 of the order"**: the heading says items 5 to 9, but the section only restates the delivered rows. After the T-3774 correction, it should say "the four delivered rows plus T-3774".

## 5. Cross-area observations (for the owner, not for a writer)

1. Delivered rows are common: assets 5, master 3, tenant-admin 5, designer 3, stock 2, platform now 5 (the four listed plus T-3774). The BA source pages read an older tree in every area; one rule for all pages is cheap: "before a verdict READY, run `git log origin/main --grep` for the row's keyword". It would have caught T-3774.
2. The heading form of the verdict differs: "**Verdict: ...**" (platform, assets, mes), "VERDICT:" (stock, master), "Verdict:" (exam, maintenance, procurement). A tool that reads the pages by the string needs one form.
3. The heading of the row: platform writes `NOTE FOR T-xxxx`; designer writes `NOTE FOR T-xxxx — BP-...`; others write the row id first. Not a defect.
4. Two areas (designer, mes) flag main as red on `check_catalog.py` for an unrelated reason; the platform page does not say whether it ran the check. Add one line if it did.
5. UNVERIFIED sources are everywhere: no page opened a book. The standing rule asks for two recognised sources; no area proves it. This is the open owner question, not a platform one.

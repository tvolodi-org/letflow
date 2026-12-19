# BA cross-check of `backlog-sharpened-exam.md` (T-4014)

Docs only; nothing run on QA. Product read through `git show origin/main:<path>` / `git grep ... origin/main` (revision of 4 Dec 2026). Page under review: `docs/bp/backlog-sharpened-exam.md` (4 sections: T-3788 E1, T-3789 E2, T-3790 E3, T-3765 E5). Compared with the nine other `docs/bp/backlog-sharpened-*.md` pages and the three reviews already merged (designer, master, platform).

Result in one line: **2 of 4 verdicts agreed as written (E1, E2 with one added condition each), 2 agreed with a corrected text (E3, E5); 5 code places wrong or moved; 1 missing producer found; 3 cross-area inconsistencies; 0 invented clause numbers.**

## 1. Sources

| Check | Finding |
|---|---|
| Source of the rows | The page says `docs/backlog-candidates-exam.md` (T-3745) is not on main and the rows came from the task text. Same form as the designer, maintenance, master and mes pages. OK. |
| UNVERIFIED mark | ISO/IEC 23988:2007, 1EdTech QTI 3.0 / LTI and NIST RBAC (ANSI INCITS 359-2004) are marked "clause UNVERIFIED"; no clause number is written anywhere. Same convention as the other pages. OK. |
| Two sources per item (D-252) | E1: three named sources (23988, QTI/LTI, RBAC) in the common ground. OK. **E2: one source only** ("WCAG 2.2 and the product's design system", WCAG itself marked UNVERIFIED); the product's own design system is not a recognised external source. Fix: add a second recognised source for "assign from the object's own page, confirm a withdrawal" (for example ISO 9241-110 dialogue principles, as the designer page cites it, marked UNVERIFIED) or write "second source not found". **E3: no new source**, it says "standards: as the common ground" and cites the repo's own walk `docs/uat/exam-assigned-walk.md` (exists on main). A scenario item may do that, but say so: "sources: the lifecycle of the common ground; the walk is the product's own". **E5**: the same ("as the common ground"; 23988 "integrity of time limits", clause UNVERIFIED). The time-limit claim is not in the common-ground line, which says only access, records and withdrawal: widen that line or drop "integrity of time limits". |
| Fit of the sources | QTI/LTI is a delivery/interoperability spec, it does not say who may assign; it supports "an assessment is delivered to an assigned audience" only. Keep, but do not let it carry the permission rule: the RBAC source carries that. |
| Cited scenario/doc files | `docs/uat/exam-assigned-walk.md`, `test/uat/processes/BP-EXAM-01..07-*.json`, `SEC-EXAM-01..05-*.json`, `docs/bp/exam.md` all exist on main. The page's claim that `exam-security*.json` does not exist is right. OK. |

## 2. CORE vs TENANT split

The rule on the other pages: core = behaviour of the books; tenant = data or setting the tenant already owns; a deviation is named "Deviation stated (D-252)".

1. **Format.** The exam page puts one "Common ground" paragraph on top and a short "Core / Tenant" line inside each item (point 2). The assets, designer and platform pages repeat a numbered "Core vs tenant" point per item with the same words. Substance is the same; the exam page is the only one with the paragraph on top, which hides that E2, E3 and E5 differ. Keep, but E5 point 2 should open with "Core:" (it does) and E3 point 2 must be worded as the tests-only items on the other pages (see 3).
2. **Tests-only items (E3, E5).** Exam: E3 "Tenant customization: none; it runs on the tenant with the exam module"; E5 "Tenant customization: the exam's own time limit and tab policy". Designer/platform/master/procurement use "no customization point". Corrected text for E3: "Core only: scenario work, no tenant customization point." For E5 keep the time limit and tab policy (they are data of the exam record, stored in `exam` fields, see check below) but say "data of the record, not a customization point of the core", as the designer review asks for the interval of a job.
3. **E1 permission.** The page recommends reusing `:ExamAuthoringWrite` and says "tenant: which role holds the permission". The golden shows `ExamAuthoringWrite` true for PLATFORM_ADMIN (computed catch-all) and false for AGENT_RUNNER, CANDIDATE, PROCESS_DESIGNER (`priv/permission_matrix/effective.golden`). The page says "TENANT_ADMIN-only grant"; the TENANT_ADMIN row is a second computed catch-all that I did not re-open in this round: state "TENANT_ADMIN, by the all-tenant-scope clause of `authorization.ex`" only after quoting the lines (the BA note rule), or write "as the other `ExamAuthoringWrite` routes". Consistent with the tenant-admin page, which also says a grant is a tenant choice.
4. **Customization points that do not exist yet.** E1 says the tenant customizes "the notification template `exam_assigned` (a template of the core catalogue)". The template exists (`lib/letflow/notification_templates/registry.ex`), but its producer `Notifications.assigned/2` (`lib/letflow/modules/exam/notifications.ex`) has **no caller** in `lib/` (grep `assigned(` over `origin/main:lib`: only the definition and its catch-all clause). The mes and maintenance pages mark such a point "no producer yet". See 3 and 4.

## 3. Places in the code (each opened on origin/main)

| Claim of the page | State on origin/main | Verdict |
|---|---|---|
| `lib/letflow/modules/exam/session.ex` `check_assigned/3` reads `exam_assignment`, `exam_id`, `active == true`, kinds `all/user/group/org_unit` | `check_assigned` starts at 923; the query is `query_all("exam_assignment", [eq("exam_id", exam_id), eq("active", true)], prefix)`; `assignment_matches?` 937-946 has the four kinds | OK (the range ends at the match function; fine) |
| `lib/letflow/modules/exam/session.ex` the check casts with `Ecto.UUID.cast` | the cast is in `group_assignment_matches?` (about 950-957; the comment line "`Identity.group_member?/3` raises on a non-UUID id, so the id is cast first (INV-8)" sits just above) and **only for `group`**; for `user` the id is compared as a string (`assignee_id == candidate_id`) | **Wrong claim, not only wrong line.** Refusal 4 of E1 ("a `user`/`group` id that is not a UUID ... 422/404 (the check casts...)") is false for `user`: the reader does not cast it. The route must validate both ids itself; say so, do not cite the reader as the source. |
| `lib/letflow/modules/exam/session.ex` org_unit "matches nobody" when the org module is not installed | `org_unit_assignment_matches?` is at 963-978; the fallback clause returning `false` is `lib/letflow/modules/exam/session.ex`; the matching clause reads the `org_unit_membership` type (`lib/letflow/modules/exam/session.ex`) | **Moved**: cite 963-978 / 978. |
| `router.ex` authoring routes | `authz_post "/authoring/:entity_type"` 262, put 266, delete 270, end 272 | OK |
| `lib/letflow/modules/exam/exam.ex` `route_policies` | the exam rows run 97-108 and the three authoring rows are 106-108; the list starts earlier | OK (cite 106-108 for the authoring rows) |
| `lib/letflow/modules/exam/authoring.ex` `create_assignment/2` only creates | `def create_assignment(%{entity_type: "exam_assignment"} ...)` at 131; its doc says "no route writes it yet; this is the system path for the mix seed task"; it calls `Records.create_record(attrs, prefix, exam_owner())`, with a `# scope-all: REQ-582 seed task` comment | OK. Note: the comment says "seed task", so the new route's call needs its own `# scope-all` reason (the page's pitfall 5 says that). |
| `exam_owner/0` in `authoring.ex` | `defp exam_owner` at 137, `ManagedTypes.owner_for!(Exam)` | OK (private; E1 adds a function inside the same module) |
| `catalog.ex` `create_via_module_surface` also calls `create_assignment` | the function is at `catalog.ex`; the `create_assignment` call is at about 205 | **Moved**: the definition is 199, not 204. Keep the arity statement. |
| `test/letflow/routers/exam_managed_types_http_test.exs` pins the managed set | `@six`, `@ten`, and `@managed ... ++ ["exam_assignment"]` are at 55-60 | OK |
| `length(snapshot) == 327` at `test/letflow/api/route_scope_self_service_test.exs`, `test/letflow/api/tasks_route_classes_test.exs`, `test/letflow/api/route_scope_resolver_test.exs` | all three lines read `assert length(snapshot) == 327` | OK. Pins age with each merge: state "+N from the value at implement time". |
| `web/src/modules/exam/BilimBagaAdminPage.tsx` | the gap comment is at lines 9-15 (the "THE exam_assignment GAP" block begins at 9); the note div is 64-78; the message use is line 77 | OK |
| `web/src/i18n/entitiesMessages.ts` three catalog keys | `git grep` finds `examAssignmentGap` at exactly 265, 447, 629 | OK |
| `ExamBuilderPage.tsx`, `exam.api.ts` | both exist (`web/src/modules/exam/`; the page is 683 lines) | OK |
| E5: files `BP-EXAM-07-security-roles-and-crafted-input.json`, `SEC-EXAM-05-crafted-input-and-replay.json` | both exist | OK |
| E5: `docs/bp/exam.md` "moved to near line 264 and the Gaps list" | the page text is itself unclear. Real places: the deadline refusals of BP-EXAM-07 are `docs/bp/exam.md`; the planned item "certificate issued twice for a real finished session, an answer or signal after the deadline: planned" is `docs/bp/exam.md` | **Moved**: 482 is now 491; 266 is not the deadline text (162-163). Cite by text, as the page already advises. |
| E3: BP-EXAM-03..06 statuses "partial" | `exam.md` lines 104, 142, 183, 222 each say "STAYS PARTIAL (the assigned part has no runner scenario...)" | OK |

Unverified in this review: the exact line of the `Ecto.UUID.cast` call (read in a window 923-960, comment and function seen, line number not counted); `authorization.ex` catch-alls (not opened).

## 4. Verdicts

**E1 (T-3788): READY, agree, with three additions to the text.**
- Add: "`Notifications.assigned/2` (`notifications.ex`) is defined and tested but no `lib/` code calls it; the route must call it after a successful create, or the `exam_assigned` template of the common ground has no producer. Decide in the PR (core: the notification belongs to the assignment write)."
- Replace refusal clause 4: "a `user` or `group` id that is not a UUID, or not a member of the tenant: refused by the route's own check (the reader does not cast `user`; it casts `group` only, `session.ex` group clause)."
- "Withdraw is needed by E3's cleanup" is right; add that the withdraw body is the PUT of one field `active: false` and must refuse any other field (schema-only body).

**E2 (T-3789): READY after E1, agree.** Corrections: (a) second source (see 1); (b) the page's row "pick candidates" correction is right, and the check was cheap: `git grep` for a user picker over `web/src/modules/exam` and `web/src/hooks` finds none, so the first slice is **assign by group and "all" only** (the user kind waits for a user-search read route). Write that as the decision, not as "check before sizing".

**E3 (T-3790): NEEDS A CHANGE OF THE ROW, agree with the page, corrected text:**
"Split in two tasks. E3a: BP-EXAM-03 and BP-EXAM-04 (assign, list, start, second start answers 409 naming the open session, answer, submit) on a disposable exam created by the scenario. E3b: BP-EXAM-05 and BP-EXAM-06 (short-text grading by the administrator, final score, certificate once). Depends: E1 including withdraw. E3b also waits for the question of sessions and certificates that have no delete: cleanup withdraws the assignment and removes the exam draft and says what stays (finished session, certificate). Size: ~150 each. Refusals: no second candidate in the roster, so 'an unassigned candidate is refused' is stated as not covered; no token 401 is a runner task."

**E5 (T-3765): NEEDS A CHANGE OF THE ROW, agree, corrected text:**
"Files: `BP-EXAM-07-security-roles-and-crafted-input.json` and `SEC-EXAM-05-crafted-input-and-replay.json`. Depends: E3a (it needs an open session) and E3b for the certificate half; split the deadline half (a, b) from the certificate half (c). Planned items in `docs/bp/exam.md` are the line 'certificate issued twice ... planned' (line 491 at this revision) and 162-163 for what is already played; cite by text. The deadline needs a short time limit set on the scenario's own exam; say which field of the exam record carries it before writing the step."

## 5. Cross-area points for the owner (not edits to this page)

1. The exam page shows an item whose `Core vs tenant` names a tenant customization (the `exam_assigned` template) with no producer; the same class on the maintenance page is marked "no producer yet". One rule: a customization point is named only with its producer cited, otherwise "planned, no producer".
2. Every "route-count pin" list (E1 pitfall 5) repeats on the tenant-admin, platform and stock pages with other literals; all of them must be re-derived at implement time (pins moved to 327 here).
3. The three pages T-3790 / T-3765 / T-3788 point at one another (E3 after E1, E5 after E3) with no `after` row in the queue text; the engine holds a task only through `after`, so the BA's "depends" must be turned into that field by the operator.

<!-- BA cross-check of docs/bp/backlog-sharpened-procurement.md (T-4018, 4 Dec 2026). DOCS ONLY: nothing run on QA, no product clone.
     Code read with `git -C product show origin/main:<path>` (origin/main fetched 4 Dec 2026). Compared with the other nine
     docs/bp/backlog-sharpened-*.md. Citation rule D-251/D-252: UNVERIFIED stays marked, no clause number invented. -->

# Review of the sharpened backlog page: area procurement

Result in one line: the page is accurate on the code (every route, line and pin I opened is still right), but three verdicts
should change (T-3832, T-3833 depend on more than "after T-3830"; T-3807 may be closed as delivered except one file), two
sources are cited in a way the other areas do not do, and the page has one wrong module-file name.

## 1. Sources: cited the same way across areas?

| Check | Procurement page | Other areas | Finding |
|---|---|---|---|
| UNVERIFIED marker | S1..S4, every clause number marked | the other nine pages mark the same way | Consistent. |
| Where sources are cited | once at the head (S1..S4), items refer to them | assets, stock, mes, maintenance: once or per module; platform, tenant-admin: per item | Same form as assets/stock. Platform and tenant-admin differ; not wrong. |
| Two recognised sources per item | T-3830: S3 + S2 + S4 (S2 is a security control, not a purchasing source). T-3831: S3 + S1 8.4. T-3832: S2 + S3. T-3833: S3 + S1. T-3829: S3 + S1. T-3807: S4 only, and it says "UNVERIFIED as a citation for this item" | maintenance gives one source and says so | **T-3807 has one weak source**: say "one source, UNVERIFIED" (as maintenance does for its test rows). It is a test-only item, so the rule is met by saying so, not by inventing a second. |
| S1 "8.4 supplier evaluation records" (T-3833) | sub-clause marked UNVERIFIED | ISO 9001 clauses are cited in stock, mes with the same mark | Consistent. "8.4 on defining needs before ordering" (T-3831) and "8.4 on controlled changes" (T-3829) are two different readings of one clause: neither is quoted. Both stay UNVERIFIED; do not read them as an opened text. |
| S2 "ISO/IEC 27001:2022 Annex A 5.3" | control name given, text UNVERIFIED | not used in other areas (they use OWASP ASVS, INV-5) | OK as marked. Note: this is the only item set that rests on a security standard for a business rule (no self-approval); the product's own rule is `lib/letflow/modules/procurement/decisions.ex` and that is the stronger source. |
| Origin of the input rows | not stated | assets, designer: "the BA page is not on main"; maintenance: "not in this tree" | **Add one line**: say whether `docs/backlog-candidates-procurement.md` exists. `git ls-tree origin/main` shows no procurement backlog file besides this page. |
| "Edition UNVERIFIED" of S3 | yes | stock/mes cite no edition at all | Fine; keep. |

## 2. CORE vs TENANT split: one rule across areas?

The rule of the other pages: CORE = the behaviour the books and the module fix; TENANT = a named customization point (setting,
process definition, list from a master table). A deviation lists the options (core change / module setting / none).

| Item | Page says | Inconsistency |
|---|---|---|
| T-3830 | TENANT = "which roles see it (needs role grants)" | **Not a tenant customization today.** `role_grants: %{}` (lib/letflow/modules/procurement/procurement.ex) and the moduledoc (lib/letflow/modules/procurement/procurement.ex) say a grant is "a widening that needs per-tenant grant snapshots". The page calls it a tenant decision and, in point 4, an owner decision: pick one. Rule of the other areas: an owner decision is NEEDS_INPUT, not TENANT. Write "OWNER DECISION (production access): not decided here". |
| T-3830 | "the list cannot be a tenant customization, it needs a core backend list route" with options (a)(b)(c) | Good: the clearest statement of the deviation rule among the pages. But option (b) "a module setting" cannot create a read API; delete it (a setting does not add a route). |
| T-3832 | TENANT = "who decides and thresholds: a process definition owns them" | Consistent with lib/letflow/modules/procurement/procurement.ex ("no approval route, threshold, assignee or delegation: a process definition owns those"). |
| T-3833 | "a tenant list of suppliers is a customization point not yet existing (option: a module setting)" | Consistent with T-3830's treatment of a missing point. The page does not say whether suppliers come from catalog_items; `line_events.ex` says "There is no supplier or purchase-order master table: `identifier` is text and `source_system` names the system" (supplier fields `source_system`, `identifier`, `display_name`). So the supplier list is a missing point, not an existing one: the page's wording is right. |
| T-3831 | TENANT = priority and line-kind lists, units, departments (catalog_items, org) | Consistent: `lookups/1` reads `CatalogItems.lookup` and `Org.lookup` (lib/letflow/modules/procurement/purchase_requests.ex). |
| T-3829, T-3807 | "nothing to customize" / "none" | Consistent with exam, maintenance ("all core"). |

Net: one real inconsistency (T-3830 roles), one dead option (T-3830 (b)).

## 3. Code places: do they exist on origin/main?

Opened on origin/main, 4 Dec 2026 - **all exist as cited**:
`router.ex` (create) (read) (submit, whitelist `version_no content_hash idempotency_key`) (revise),
 (decisions) (line read) (officer, supplier, reference, cancel); 14 `authz_` routes counted;
`lib/letflow/modules/procurement/purchase_requests.ex` (`update_draft/4`: `owned/3`, `build_for/3`, `Documents.edit_draft/4`) (`lookups`);
`lib/letflow/modules/procurement/decisions.ex` (`:self_decision`); `documents.ex` (`edit_draft`); `attachments.ex` (`list`);
`lib/letflow/modules/stock/router.ex::POST /api/v1/modules/stock/documents/:id/issue` and `lib/letflow/modules/assets/router.ex::POST /api/v1/modules/assets/documents/:id/reverse` (`authz_get "/documents"`); the three pins
`test/letflow/api/route_scope_resolver_test.exs`, `test/letflow/api/route_scope_self_service_test.exs`, `test/letflow/api/tasks_route_classes_test.exs` each read
`length(snapshot) == 327`; `docs/bp/orphans-procurement.md` names `update_draft/4`; `registry.ts` has eight modules, no procurement.

**Wrong or moved:**
1. The page cites "`procurement.ex`" without a path. The file is `lib/letflow/modules/procurement/procurement.ex`
   (there is no `lib/letflow/modules/procurement.ex`). Give the full path; the `role_grants` line is .
2. "`LineEvents.cancel_line/3`": the function is `cancel_line(prefix, performer, params)` at `line_events.ex`, with the
   reason field required and `@bounds reason: 500` (), the `cancel` field list (near ). The acceptance "cancel needs a reason"
   can say "at most 500 characters" (source: ).
3. T-3829 says "check the real atom from `Documents.edit_draft`": it is `Repo.rollback(:no_draft)` from `draft_of!`
   (documents.ex). Since `owned/3` (lib/letflow/modules/procurement/purchase_requests.ex) does not check the status, a request with no open draft
   answers `:no_draft`, whose HTTP mapping the page must read in the router renderer. Name the atom in criterion (ii).
4. Moved: nothing. The pin number 327 will move when any sibling route merges: the page says "each +1" (correct), keep that.

## 4. Verdict per item: do I agree?

| Item | Page | Mine | Reason and corrected text |
|---|---|---|---|
| T-3830 list+detail | NEEDS A CHANGE | **Agree** | Add: "the status filter the approver of T-3832 needs is part of the list route" (the page puts it in T-3832's text, where nobody builds it). |
| T-3831 raise/submit/revise | NEEDS A CHANGE | **Agree** | Depends on T-3829 for draft editing: add `after T-3829`. Also, `submit` answers through `submit_for_bpm` (router.ex), not `submit`; criterion (iii)'s "503 on submit" belongs to the bpm path: say "see `submit_for_bpm/2` (lib/letflow/modules/procurement/purchase_requests.ex)". |
| T-3832 approval | READY after T-3830 | **Disagree: NEEDS A CHANGE** | The order of the rules in `decisions.ex` (moduledoc ) is: shape, lock, replay, `:self_decision` (4), binding (5), version closed (6). A requester who decides a stale version gets 403 `self_decision`, not the stale text. Corrected criterion (iii)/(iv): "a stale or changed version by a NON-requester shows the binding text; the requester sees the self-decision sentence whatever the version (rule 4 comes before rule 5)". Also keep "two administrators" as a precondition in the row, not only in the note. |
| T-3833 officer/supplier/reference/cancel | READY after T-3830 | **Agree with a change of text** | State the 409 order from `line_events.ex` moduledoc : `:not_approved` (newest version issued and approved) before `:request_closed`. Criterion (ii)/(iv) are then testable in this order. Add: supplier is a free value today (see section 2). |
| T-3807 runner scenarios | NEEDS A CHANGE | **Agree, tighter** | Right that 01..05, 08, 10, 12 and SEC-01..04 exist. Two points the page omits: (a) `procurement.json` already says BP-PROCUREMENT-11 is `implemented` while its `scenario` is None, which breaks the map's own honesty rule ("implemented only when code and a test exist"; a route test is not a runner scenario) - the task should set the status or add the file; (b) `docs/bp/procurement.md` "Gaps of the area" says BP-13 is "not implemented", `procurement.json` says `partial` with a file: the md is stale or the json is, regenerate with `bp_doc.py procurement` and say which. The new file is registered in `rc-sec-procurement.json` (it lists SEC-01..04 only, the id would be SEC-PROCUREMENT-05; `git fetch` and grep again). |
| T-3829 expose update_draft | READY | **Agree** | One fix: criterion (ii) names `:no_draft`, see section 3 point 3. "Order: 3829 before 3831" stays. |

## 5. Corrected texts, ready to paste

- T-3830, point 2, last sentence: "OWNER DECISION, not made here: who besides the tenant administrator may read requests
  (`role_grants` is empty, lib/letflow/modules/procurement/procurement.ex). Options: (a) a core list route; (b) none - a module setting cannot add a
  route." Point 3: "the list route carries a status filter (the approver of T-3832 needs it)".
- T-3832, point 4: "NEEDS A CHANGE: after T-3830. Criterion (iv): the requester sees the self-decision refusal whatever the
  version (rule 4 precedes the binding rule 5, decisions.ex moduledoc). Precondition: two administrators."
- T-3831, point 4: "NEEDS A CHANGE: `after` T-3829 and T-3830. (iii)/(v): the submit answers come from
  `submit_for_bpm` (lib/letflow/modules/procurement/purchase_requests.ex)."
- T-3807, point 4: "Close as delivered except BP-PROCUREMENT-11: one runner file (about 120 lines, SEC-PROCUREMENT-05 if free),
  register it in `rc-sec-procurement.json`, and reconcile the status of BP-11 and BP-13 between `procurement.json` and
  `procurement.md`."
- Source line for T-3807: "one source, UNVERIFIED (ISO 9241-210:2019); no second recognised source was opened."

## Not checked

The text of ISO 9001, ISO/IEC 27001, Monczka et al. and WCAG was not opened (no copy in the tree); the review judges only the
way they are cited. The supplier source in `line_events.ex` was read for the field bound only, not for a master-data lookup.

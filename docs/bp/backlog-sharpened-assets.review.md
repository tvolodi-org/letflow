# BA cross-check: sharpened backlog page of the area assets (T-4011, 4 Dec 2026)

Docs only (D-194): nothing was run on QA. Reviewed page: `docs/bp/backlog-sharpened-assets.md` (T-3925), written at
origin/main `161d00f3f`. This review reads origin/main `386a01c10` (`git show origin/main:<path>`). Compared with the
nine sibling pages `backlog-sharpened-{designer,exam,maintenance,master,mes,platform,procurement,stock,tenant-admin}.md`
(I read the heads and the Core/Tenant lines of stock, mes, maintenance, designer, platform, procurement; exam, master and
tenant-admin only by `wc`/heads: NOT cross-read in full, so a finding about them is UNVERIFIED).
Rule D-251/D-252: core as in the books, tenant customization preferred (not absolute), two or more sources, UNVERIFIED marked,
no invented clause numbers, code claims cited `file:line`.

## 0. Headline

The page is **stale on the two rows it calls OPEN**. After `161d00f3f` two merges delivered them:
- `9652d15c6` (#5402) "BP-ASSETS-06, 09, 08": files `test/uat/processes/BP-ASSETS-06-write-off.json` (14 steps),
  `-08-opening-second-approver.json` (24 steps), `-09-reverse.json` (12 steps); none has a `blocked_by`; the map
  `docs/bp/assets.json` lists BP-ASSETS-06/08/09 `implemented` with those files; `test/uat/chains/rc-bp-assets.json` lists
  BP-ASSETS-01..06, 08, 09, 13, 16.
- `51a194c1b` (#5389) "BP-ASSETS-11, 12": `test/uat/processes/BP-ASSETS-11-12-asset-count-decisions-signing.json`
  (12 steps; 4 carry `blocked_by`: w1 "WAITING FOR a runner value now-plus-hours", w2-w4 wait for w1). BP-ASSETS-11 and 12
  are `implemented` in the map pointing at that file. **That file is NOT in `rc-bp-assets.json`** (the chain has 10 entries:
  01-06, 08, 09, 13, 16): a registration gap to check against `check_catalog.py` (not run here).
So A5 (T-3784) and A6 (T-3785) are, as build tasks, **mostly delivered**; the page's "Place to start: create BP-ASSETS-06..."
would make a writer duplicate files. Also the page's own line 5 says rows came "from the task text" and the BA source page is
absent: the same pattern as designer, stock, mes (all say their `docs/backlog-candidates-*.md` is not on main): consistent.

## 1. Sources: do they exist and are they cited the same way?

| Check | Finding |
|---|---|
| Standards (IAS 16, IAS 38, ISO 55001:2014, OWASP) | Cited by title; clause numbers marked UNVERIFIED throughout. Same convention as maintenance (ISO 55001 "UNVERIFIED") and mes ("clause numbers from memory"). **Consistent.** |
| Wording of the UNVERIFIED mark | Four forms across areas: "UNVERIFIED" (assets, maintenance), "from memory, not opened" (mes, stock), "[row]" for claims taken from an absent BA page (stock), "UNVERIFIED" inside an HTML comment (platform). Not an error; propose one form: `UNVERIFIED (not opened)`. |
| IAS 38 (source 2) | Listed as a module source but **no NOTE uses it** (A3 says "intangible" kind but cites only IAS 16/ISO 55001). A cited-but-unused source: either cite it in A3 (the card kind "intangible", `kinds`/card shape) or drop it. |
| ISO 55001 for "test data is a controlled record" (A1 point 1) | Weak: the page itself says no standard governs a UAT fixture. Maintenance writes the same honestly ("the 'standard' is the product's own rule set"). Assets should do the same: replace the ISO 55001 sentence by "no business standard; product rule (idempotent fixtures, `scripts/uat/README.md` fixtures paragraph)". |
| Weygandt/Kimmel/Kieso "Financial Accounting" (source 5) | Textbook, edition/chapter UNVERIFIED. It is the only source cited for four-eyes and double entry (A4, A5). Rule asks for **two** recognised sources: A5's four-eyes point cites it plus ISO 55001 "records control", which is not a segregation-of-duties source. Add COSO Internal Control - Integrated Framework (control activities, segregation of duties; clause UNVERIFIED) or ISA 315 (UNVERIFIED), as the other areas that discuss approval do (stock names its approval rule as tenant-side; check which source it uses: not verified here). |
| "Kazakhstan form set ДА-1..ДА-4, Инв-8; `assets.ex:147`" | `assets.ex:147` reads "`count_enabled`) prints the issued count sheet: the official form Инв-8 / Түг-8 (`form=inv8` ...". It names only Инв-8 (and Түг-8, the kk title), not ДА-1..ДА-4. The ДА-n forms need their own pointer: `git grep -n "ДА-1" origin/main -- lib/letflow/modules/assets` (not run here; UNVERIFIED which file). Also source 4 has no issuing authority/order number ("Order numbers UNVERIFIED"): acceptable, but A6 point 1 repeats Инв-8 as a *practice* source, i.e. a form is cited as the standard for the practice of inventory taking. Add the Kazakh Accounting standard / Ministry of Finance order that prescribes it (UNVERIFIED) or say "form of the product". |
| Issue/PR numbers (#5386, #5388, #5387, #5399, #5401) and hashes | The commit hashes are from `git log` of the tree at that time; I did not re-resolve all five. #5402 and #5389 (new) are the two missing ones (section 0). |

## 2. CORE vs TENANT split: one rule across areas?

The rule used by every page: core = books/engine behaviour; tenant = a setting, a process definition (approval rule, role
label), a template, a `role-grants` row. Inconsistencies found:

1. **Fixed lists in code.** A5 says the write-off reason list (`shape.ex:41`) "is in code ... flag it for the owner (three
   options)": this is exactly the D-251/D-252 form of mes ("a deviation is stated with the three options and flagged").
   **Consistent.** A3 does the opposite for the card kinds ("the kinds list is fixed by the module ... Preferred
   customization: none needed") without options or a flag. One rule needed: a fixed list is either flagged with the three
   options (as A5, mes) or justified as a book rule. Propose to add to A3: "kinds fixed / low value / intangible follow IAS 16
   vs IAS 38 split: core by the books; not a customization point".
2. **Security rows "All core".** A2 says "all core, no customization point" for isolation. Maintenance M-1 says the same
   ("all core. No customization point"). **Consistent.**
3. **Segregation of duties.** A6 states there is no administrator bypass for the signer ("deliberate; core"); A5's
   `distinct_from submit` is core and "who approves" is tenant. Procurement's page: self-decision rule is CORE (line 78).
   **Consistent in direction**, but A5 lists `distinct_from` under core and the approval rule under tenant while A6 lists the
   signer **role** (`count_signer_role`) under tenant and the no-bypass under core: same split, fine.
4. **"Preferred, not absolute".** A6 writes "all exist, preferred" for the tenant settings; the standing rule says preferred
   *not absolute*. The page never names a case where core wins over a tenant setting except the signer bypass. OK, but state
   it once at the top (maintenance and platform do).
5. **Photo limit.** A3 and A7 say "tenant setting: attachment limit (tenant setting)". The page cites no `file:line`
   for the setting; other areas cite the settings schema (A6 does: `assets.ex:325`). Add the pointer or mark UNVERIFIED.
6. **A1 "All core (runner tooling)".** Test tooling is not a business function; stock/mes/platform keep such rows in the
   same "core / nothing for the tenant" form. Fine; but a fixture reading tenant settings (`count_enabled`) is a
   precondition, not a customization: say "precondition".

## 3. Code places: do they still exist on origin/main (`386a01c10`)?

Opened every cited line. OK = text matches the claim.

| Cite | Result |
|---|---|
| `assets.ex:21` (zero-sum causes), `:116/:117` (settings), `:147` (inv8), `:164` (never grantable), `:325` (`count_enabled` schema) | OK (see 1: `:147` names only Инв-8) |
| `router.ex:338` create, `:362` issue, `:378` check, `:387` reverse, `:422` get, `:447` counts create, `:459` issue, `:467` cancel, `:488` open, `:501` lines, `:519` close, `:527` sheet-signatures, `:533` scan, `:575` result, `:581` decide, `:597` sign | OK (each line is the `authz_*` macro of the route named) |
| `router.ex:475` "404 on count routes with `count_enabled` off" | **WRONG PLACE.** `:475` is `authz_get "/counts", :AssetsRead`. The 404 behaviour lives in `count_call` (used at `:448`, `:454`) and the moduledoc at `router.ex:50`. Correct text: "(`router.ex:50` moduledoc, `count_call` at `:448`; `assets.ex:116-117`)". A6 point (a) already says "`count_call`", so use that. |
| `router.ex:324` and `:373` called "stale refs of `assets.json`" | Reading `:324` (`{:error, reason} -> refuse(conn, reason)`) and `:373` (`200`) confirms they are not the route lines. Claim stands. I did not open `docs/bp/assets.json` code_refs to confirm they still cite 324/373 (UNVERIFIED). |
| `kinds.ex:64` handover, `:83` writeoff, `:92` required incl. `reason_code` | OK |
| `documents/shape.ex:41` reason codes | OK (`@reason_codes ~w(disposed lost broken expired other)`) |
| `documents/checks.ex:46-51` "event time over 96 h old / 300 s in future" | **MOVED/IMPRECISE.** `:46` is only the `@doc` of the 96-h window; `@future_seconds 300` is `:42`; the decision is `:59-60` (`event_time_in_future`, `event_time_too_old`). Correct: "`checks.ex:42` (300 s), `:59-60` (the two reasons)". |
| `documents/posting.ex:180` `complete_submit` | OK. |
| `posting.ex:521` `document_not_posted` | OK. |
| `posting.ex:453` "`:document_reversed`" | **WRONG PLACE.** `:453` is a docstring line listing reasons. The atom is returned elsewhere: find with `git grep -n ":document_reversed" origin/main -- lib/letflow/modules/assets/documents/posting.ex` (not run: UNVERIFIED line). Cite the docstring as "listed at `:453`" or find the clause. |
| `opening_checks.ex:103` | **MOVED (path).** The file is `lib/letflow/modules/assets/documents/opening_checks.ex` (not `.../assets/opening_checks.ex`); `:103` there is the `org_unit_mismatch` row. A6/A5 write the short path three times. |
| `count_signer.ex:7`, `:9-10`, `:42-46` | OK. Note `:9-10` is a moduledoc line about role kinds ("a `platform_role` row of the same name makes the role 'not configured'"); it supports `signer_role_not_configured`, NOT "no administrator bypass" as the page claims. The "no bypass" fact is shown by `check/2` at `:42-46` (`_ -> :ok` only for a held role): re-point it to `:42-46`. |
| `priv/modules/assets/pack.json:443` `distinct_from` | OK |
| `scripts/uat/README.md:401` for "runner has no now-plus-hours value" and for fixtures | **MOVED.** `:401` is now the generic rule "Mark everything you create...". The fixtures list and the sentence "opening it needs a relative-time value the runner lacks" are at `README.md:406`. Cited 3 times (A1, A6). |
| `README.md:110` `{"present": true}` | OK |
| `actors.yaml:155` admin2 | OK (`actor-qoimeks-qa2-admin2:`) |
| `planned/BP-ASSETS-06-write-off.draft.txt`, `-11-12-...draft.txt`, `planned/assets-scenarios-index.md:25` | Draft `BP-ASSETS-06-write-off.draft.txt` still exists; **`planned/BP-ASSETS-11-12-count-and-decisions.draft.txt` does not**: on main the drafts are `BP-ASSETS-08-opening`, `-09-reversal-refusals`, `-10-draft-find-correct-discard`, `-12-signing` (`.draft.txt`). `assets-scenarios-index.md` not found by `ls-tree` grep (UNVERIFIED). |

Net: 5 wrong/moved places (`router.ex:475`, `checks.ex:46-51`, `posting.ex:453`, `opening_checks.ex` path, `README:401`), 1
mis-targeted (`count_signer.ex:9-10`), 2 files missing (draft 11-12, index).

## 4. Verdicts: agree?

| Item | Page | Mine | Reason / corrected text |
|---|---|---|---|
| A1 T-3782 | NEEDS A CHANGE (close, runner task) | **AGREE, with edit** | Delivered #5386. The runner task is still real: README `:406` says opening needs a relative-time value; BP-ASSETS-11-12 step w1 is blocked for exactly this. Corrected text: "Open ONE runner task 'now-plus-hours value' (it unblocks w1..w4 of BP-ASSETS-11-12); cite README:406." |
| A2 T-3760 | NEEDS A CHANGE (close) | AGREE | SEC-ASSETS-05, 06 exist; `rc-sec-assets.json` exists. Not re-checked that both are listed in it (UNVERIFIED). |
| A3 T-3761 | NEEDS A CHANGE (close) | AGREE | Files exist and are in `rc-bp-assets.json`. |
| A4 T-3783 | NEEDS A CHANGE (close) | AGREE | 03/04/05 in the chain. |
| A5 T-3784 | **READY** for 06, 09; NEEDS A CHANGE for 08 | **DISAGREE: NEEDS A CHANGE OF THE ROW (close as delivered)** | #5402 delivered 06, 08, 09; none is blocked; all in the chain. The page's premise "08 is a skeleton with `blocked_by`, needs an xlsx import" is false: 08 has 24 unblocked steps. Corrected text: "Delivered by #5402 (06, 08, 09). Close. Remaining check for the owner: that the QA tenant has `admin2` with a login (UAT assumption on `actors.yaml:155`) and that 08 passes on QA (nothing was run here)." The opening card path (`org_unit_mismatch`, `documents/opening_checks.ex:103`) is covered by the opening file: confirm by reading the 08 steps (I did not read their bodies: UNVERIFIED). |
| A6 T-3785 | NEEDS A CHANGE (split 11a READY / 11b-12 skeletons) | **PARTLY DISAGREE** | The file already exists with the split the page proposes: steps up to the count order are live, w1-w4 `blocked_by` the runner value. Corrected text: "Delivered as one file (#5389). Open items: (1) add `BP-ASSETS-11-12` to `rc-bp-assets.json` (absent); (2) the runner now-plus-hours task (A1); (3) a roster actor holding `count_signer_role` (no such actor in `actors.yaml`: re-check, the page says only admin, admin2, storekeeper exist on `qoimeks-qa2`; I did not re-grep)." Pitfall (i) of the page (signer actor) may or may not be handled in the file: not read. |
| A7 T-3762 | NEEDS A CHANGE (close) | AGREE | 13 and 16 in the chain. |

Side effect: the "Finding for the whole page: 5 of 7 rows are merged" must read **7 of 7 delivered as files** (A6 partly:
steps blocked by the runner). The page's second pitfall ("`assets.md` Gaps still lists 06-12") is now probably wrong the
other way: `docs/bp/assets.json` marks 06, 08, 09, 11, 12 `implemented`; regenerate with `python3 scripts/bp/bp_doc.py assets` and
check `--check all`.

## 5. Suggested replacement for the page header (copy-ready)

"Read at origin/main `386a01c10`. All seven rows are delivered as files: A1-A4, A7 by #5386, #5388, #5387, #5399, #5401;
A5 by #5402; A6 by #5389 with steps w1-w4 held by the runner (now-plus-hours). Open work: the runner value; a count-signer
actor on `qoimeks-qa2`; chain entry for BP-ASSETS-11-12. Verdict of every item: close, except those three."

## 6. Not checked (stated, not guessed)

- Bodies of the 06/08/09/11-12 files against the code (only step counts and `blocked_by` read).
- `check_catalog.py` / `bp_doc.py --check` state (no run; D-194).
- Exam, master and tenant-admin pages (split and sources not cross-read).
- Truth of external clauses; all remain UNVERIFIED as on the page.

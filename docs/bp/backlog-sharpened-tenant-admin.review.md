# Cross-check of the sharpened backlog page: area tenant-admin (T-4017)

Docs only. Page reviewed: `docs/bp/backlog-sharpened-tenant-admin.md` (T-3930), against `origin/main` read with
`git show/grep origin/main` on 4 Dec 2026 (branch 0 behind). Other nine pages read for the cross-area checks
(assets, designer, exam, maintenance, master, mes, platform, procurement, stock). Standing rule D-251/D-252.

## Result in one table

| Item | Page verdict | My verdict | Why |
|---|---|---|---|
| TA-B1 T-3779 | NEEDS A CHANGE | agree | delivered by `117ba758f` (commit exists, title "check_processes.py resolves routers forwarded at /tenant/<name>") |
| TA-B2 T-3810 | NEEDS A CHANGE | agree | `021da6b39` (#5383) exists; file has 15 steps, `bp_entry` BP-TENANT-ADMIN-33, dry_run present |
| TA-B3 T-3811 | NEEDS A CHANGE | agree | `9464cb5fb` (#5384); file 9 steps, BP-38, dry_run present |
| TA-B4 T-3780 | NEEDS A CHANGE | agree, one wording fix | `382766102` (#5382); 11 steps, BP-37. Title of the commit says "sign-in and token lookup", not "company routes": see point 4 |
| TA-B5 T-3812 | NEEDS A CHANGE | agree | `161d00f3f` (#5385); 10 steps, BP-35 |
| TA-B6 T-3781 | NEEDS A CHANGE | agree, test pointer wrong | button exists; the test cited as `:67-80` is not the export test: see point 3 |
| TA-B7 T-3813 | READY | **disagree: NEEDS A CHANGE** | the web permission constant does not exist yet, and the nav entry lives in `AppShell.tsx`, not only `router.tsx` |
| TA-B8 T-3814 | NEEDS A CHANGE | agree | split bundle / logo is right; `putRaw` absent confirmed |
| TA-B9 T-3821 | READY | **disagree: NEEDS A CHANGE** | same missing `P.NotificationTemplatesManage`; the "READY" ignores it although the page itself lists it as a pitfall |

## 1. Sources: do they exist, are they cited the same way across areas

- The page cites only standards and books by title, with UNVERIFIED on every clause: ISO/IEC 27001:2022 Annex A,
  OWASP ASVS 4.0 V4/V12/V2/V3, OWASP API Top 10 2023, RFC 6750 s.3, RFC 4180, ISO 9001:2015 7.5.3, Directive
  2006/112/EC art. 226, Fowler PoEAA, Humble/Farley CD, Hohpe/Woolf EIP, GDPR art. 5(1)(c). All of these exist as
  documents. Not one clause number is invented; none was opened in the step, and the page says so (line 5-7).
  The common-sources paragraph for B1-B5 and the per-row lists are consistent: UNVERIFIED stays marked.
- **Weak points (name each):**
  a. TA-B1 ("practice: a static check must agree with the router, no standard clause, a tooling rule") has ONE
     source and it is not a recognised source. D-251/D-252 asks for at least two. It should say "tooling row,
     no external source applies" (as stock does for its runner row, `backlog-sharpened-stock.md` line 39) instead of
     naming a practice with a number-less authority. Same for TA-B6 on RFC 4180 + one ISO control: that is two, fine.
  b. TA-B4 cites "OWASP ASVS V2/V3" and RFC 6750 s.3. RFC 6750 s.3 is the `WWW-Authenticate` section, which fits.
     But the route does not say it sends that header; the page does not claim it, good, but it should not be read as a
     requirement of this row.
  c. "Directive 2006/112/EC art. 226" is the content of an invoice (number included): right topic, UNVERIFIED stays.
- **Cross-area form of citing:** assets (`backlog-sharpened-assets.md` lines 8-12) cites the sources ONCE for the
  whole module with the sentence "clause numbers I could not open are UNVERIFIED"; tenant-admin cites the common
  block for B1-B5 and then per row. Platform, mes and stock cite per row. Inconsistency: three styles (module
  block, common block + rows, per row). The content is the same; the owner should pick one (my proposal: a single
  "Sources" block at the head and a per-row line only for a source specific to that row), but this is a form fix, not a
  wrong source.
- The page header says the input page `docs/backlog-candidates-tenant-admin.md` is NOT in the tree and the rows came
  from the task text. I checked: `git ls-tree origin/main docs/ | grep backlog-cand` returns nothing. True.

## 2. CORE vs TENANT CUSTOMIZATION: one rule across areas?

Rule of D-251/D-252: CORE as in the books; tenant customization preferred (not absolute); a deviation is stated.

Inconsistencies found:
1. **Form.** tenant-admin writes "Core vs tenant: refusal core; role grants tenant" as one sentence for five rows
   (B1-B5). Stock and master write a full item "Core vs tenant. CORE: ... TENANT: ..." with a stated deviation
   ("no tenant option, because a tenant-set limit would reopen the bomb risk", stock line 30). tenant-admin does not
   state a deviation for B3 (upload limits "are core") although the same reasoning applies; add the one-line reason
   there ("a tenant-set size limit would reopen the oversize risk").
2. **Where a deployment setting sits.** tenant-admin B3/B8 put `:tenant_logo_upload_enabled` as "a deployment setting,
   not a tenant one" (`config/config.exs:227`, confirmed). Platform and mes pages treat comparable switches as a tenant
   setting. The logo flag is an application env, so tenant-admin is right; the other areas should say the same where
   their switch is an env. I did not re-audit those pages' flags in this review.
3. **Platform authority.** B9 says the template permission is "held by TENANT_ADMIN and PLATFORM_ADMIN". Golden lines
   confirm it (`effective.golden:300` PLATFORM_ADMIN true, `:860` TENANT_ADMIN true). The page does not say that
   PLATFORM_ADMIN is a catch-all of the computed grants (other areas that name a platform grant quote
   `authorization.ex`); no error, only a missing line to quote.
4. B7: the numbering engine core and the period/prefix/padding tenant is the right split and matches the books
   (numbering is a core control, format a setting). Agree.

## 3. Code places on origin/main: which exist, which moved

Checked by reading each line. OK = the line says what the page claims.

| Page cite | Result |
|---|---|
| `scripts/uat/check_processes.py:75-83` forwarded_mounts | OK (def at 75) |
| same `:207-218` Routes.match | MOVED by one: def is `:206`, the `mount + route` branch is `:215-216`. Use `:206-218` |
| `lib/letflow/plugs/api_pipeline.ex:222-271` forwards | OK (`:222` settings, `:271` solutions) |
| `scripts/uat/tests/test_check_processes.py:318-346` | OK in range: tests at 330, 337, 344 (three tests: "met by 3 tests" is right) |
| `tenant_logo.ex:25-31`, `:21`, `:36-44` | `:25` PUT, `:29` DELETE OK. **`:21` is wrong**: the allowed-types text is `@allowed_detail` at `:23`. `:36-44` OK (`handle_put` 35-44) |
| `config/config.exs:227` | OK |
| `tenant_config_bundle.ex:28, :32, export_parts` | OK (`export_parts` is at `:103`) |
| `number_sequences.ex:28, :30, :40, :50-56` | OK (422 texts at `:50` and `:59`; the "one text on purpose" line is `:59`, so cite `:50,:59`) |
| `notification_templates.ex:40, 60, 69, 73, 77` | OK (note: `:60` is `GET /catalogue` guarded by `:DefinitionsRead`, not `NotificationTemplatesManage`; the page says "no write route" for it, right, but lists it among the Manage routes in point 3: reader may take it as Manage) |
| `notification_deliveries.ex:22` and `status is invalid` | OK (`:30`) |
| `approval_rules.ex:38` | OK |
| `separation_of_duties.ex:82` | OK (`def check/5`; the claim-time guard is `check_for_claim` at `:184`, worth naming for B5 "cannot complete") |
| `audit.ex:149,407` | OK (`@csv_header` and the CRLF join) |
| `AuditLogPage.tsx:105-121, :146-148, :152-157` | OK (`onExport` 105, button 146, truncated 153, failed alert 156) |
| `AuditLogPage.t1557.test.tsx:67-80` | **WRONG.** The export test is `W2` at `:126-141`; `:107` W1. And `audit.export.failed` is **not** asserted anywhere in that file (no hit): the page's "check the test file for audit.export.failed first" has its answer: not tested. |
| `web/src/router.tsx:172` approval-rules | MOVED: `:171` (import at `:55`). Also the NAV entry is in `web/src/components/layout/AppShell.tsx:80`, not in the router |
| `web/src/api/client.ts:408` `postRaw` | OK; no `putRaw` (grep) |
| `effective.golden:300,860` | OK |

## 4. Verdicts: agree or not, with the corrected text

**TA-B1, B2, B3, B5, B6, B8: agree** (delivered or correctly split). Two text fixes:
- B6: replace the test pointer with "`AuditLogPage.t1557.test.tsx:126-141` (W2: export request, truncation note); the
  `audit.export.failed` alert (`AuditLogPage.tsx:156`) has no test: a 10-line test is the only possible remainder".
- B4: replace "delivered by #5382 for the company routes" with "#5382 delivers the no-token case for the sign-in and token
  lookup routes (commit title), 11 steps, anonymous actor". The page says "company routes"; the commit title names
  "sign-in and token lookup". Open `SEC-ID-09-no-credential-on-company-routes.json` and align the title of the row with
  what it really calls (I read the file's counts, not each step).

**TA-B4:** agree NEEDS A CHANGE. The remaining wrong/expired/other-realm cases are a runner task: agree, and the
map still shows BP-37 `partial` (checked).

**TA-B7 (T-3813): page says READY. I say NEEDS A CHANGE.** Reasons, all from main:
- `git grep NumberSequencesManage origin/main -- web/src` finds it only in `web/src/dev/harness/navRoleAccess.ts`;
  the constant list `web/src/auth/access/types.ts` (where `ApprovalRulesManage` is at `:42`) has no
  `NumberSequencesManage`. So `<RequirePermission permission={P.NumberSequencesManage}>` does not compile today.
- The nav entry belongs in `AppShell.tsx` (the `ApprovalRulesManage` entry is at `:80`), not in `router.tsx` alone.
- Corrected text for the row: "Add `NumberSequencesManage` to `web/src/auth/access/types.ts`; route in `router.tsx`
  beside `:171`; nav entry in `AppShell.tsx` beside `:80`; API is create and list only; two 422 texts at
  `number_sequences.ex:50,:59`". Then READY. Size is still one change.

**TA-B9 (T-3821): page says READY as two tasks. I say NEEDS A CHANGE (small).**
- Same fact: `NotificationTemplatesManage` appears in `web/src` only in `api/notificationTemplates.ts` (a comment, line 10)
  and `navRoleAccess.ts`; it is absent from `types.ts`. The page lists "must exist in the web permission constants"
  as a pitfall but still says READY. It does not exist: slice 1 must add it first.
- The page puts `GET /catalogue` (`:60`, permission `DefinitionsRead`) next to the Manage routes: slice 1 needs both
  permissions (the existing hook uses the catalogue). State that.
- Corrected text: "Slice 1 adds `NotificationTemplatesManage` to `types.ts` and uses `DefinitionsRead` for the catalogue; the
  rest as the page. Slice 2 (log) uses the Manage permission, `notification_deliveries.ex:22`."

**TA-B8: agree on the split.** One more fact for the text: the PUT body key `_logo` is produced by the router's raw
body handling (`tenant_logo.ex:38-40`: `%{"_logo" => bytes}`), so a `putRaw` must send the raw bytes with the image
content type, as the page says; that is consistent.

## 5. Things that are wrong in the header, minor

- "five of the nine rows are already delivered" : B1, B2, B3, B4, B5 are five, plus B6 the existing button: that is SIX
  rows with nothing to build. Fix the headline to "six of nine".
- Map statuses: `docs/bp/tenant-admin.json` has BP-33, 34, 35, 37, 38, 40, 44 `partial` and BP-17, 18, 26, 29
  `implemented` (read from main). BP-29/17/18/26 are `implemented` although the page says the screens do not exist: the
  status refers to the API, so the page should say "implemented as API, no web screen" to avoid reading it as a map error.
- Owner-facing: no UNVERIFIED mark was dropped; no invented clause. The review does not mark any source as wrong.

Checks run: `git show/grep origin/main` on every file above; counts of steps via a JSON read of the four process files;
`git log -1` on the six commit ids (all exist). Not run: `check_catalog`, nothing on QA (docs only).

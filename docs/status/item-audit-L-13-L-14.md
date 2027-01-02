# Item audit: L-13 and L-14 — what of the item outcome is not built

Written 2027-01-02 for the owner's item list (the dashboard items L-00..L-27 of the owner's order of
work). The item rows were read from the engine's own table (`state/team.db`, table `items`); the
status written there is the dashboard's, not the truth. Every part of an outcome was checked against
the CODE of the product's `origin/main` = `36181858e70e1580ddded2c148fe1345014bcb28`, not against a
task count or a document. Nothing in the product was changed by this audit.

The status vocabulary is the owner's: `idea`, `designed`, `building`, `on_qa`, `accepted`,
`in_production`. `on_qa` is used only when a user can really use the thing on QA.

**Sources used.** `docs/requirements.yaml` (REQ-355, REQ-356, REQ-357, REQ-584, REQ-592, REQ-595,
REQ-597, REQ-600, REQ-612, REQ-629), `docs/bp/exam.json` (BP-EXAM-01, BP-EXAM-02, BP-EXAM-06),
`docs/bp/orphans-exam.md`, `docs/testing/uat-mail-trap.md`, `docs/uat/exam-assigned-walk.md`, the
code under `lib/letflow/modules/exam/` and `lib/letflow/`, the screens under `web/src`, the UAT
files under `test/uat` and `test/fixtures/uat`.

---

## L-13 — Exam application: notifications, signatory, question editor

**Outcome (the engine's row):** "Exam notices, signed certificates, a question bank screen"
**Dashboard status now:** `designed`
**True status: `building`** — the certificates and the question bank screen are built and usable on
QA; the notices are half built (the in-app notice works, the reminder does not exist and the e-mail
channel reaches nobody on QA); and the question editor is refused for a plain administrator.

| Part of the outcome | Built? | Evidence on `origin/main` |
|---|---|---|
| The in-app notice that an exam was assigned to the candidate | **built** | the kind `exam_assigned` is in the closed list of `lib/letflow/user_notifications.ex::Letflow.UserNotifications`; the row is written by `lib/letflow/modules/exam/notifications.ex::assigned` next to the mail of the same event, and it stands behind no switch; the three language texts are in `web/src/components/layout/notificationMessages.ts::notificationMessages`; the link of the kind is declared by the module that owns the screen (`web/src/modules/exam/index.ts::examModuleDefinition`) |
| The in-app notice that the result of an exam is known | **built** | the kind `exam_result` is in the same closed list; the row is written by `lib/letflow/modules/exam/notifications.ex::result` for the candidate of the scored session alone; a replayed submit and a grading-pending outcome write no row; the texts and the link are in the same two files |
| The e-mail of an exam assignment and of a result | **built, off by default — nothing arrives on QA** | `lib/letflow/modules/exam/notifications.ex::assigned` and `lib/letflow/modules/exam/notifications.ex::result` start the deliveries of the keys `exam_assigned` and `exam_result`; the three keys carry their own en/ru/kk wording in `lib/letflow/notification_templates/registry.ex::Letflow.NotificationTemplates.Registry`. Two gates stand in front of them: the application switch is false in the shipped configuration (`config/config.exs`, the key `exam_notifications_enabled`), and Letflow's own mail is not configured on QA at all — no mail variable is set, so the adapter is the `Noop` default and every attempt is written down as `skipped` / `adapter_noop` (`docs/testing/uat-mail-trap.md`). The UAT scenarios of the exam notices are blocked by that environment (`test/fixtures/uat/scenario-env-limitations/bilimbaga-exam-notifications-2-result-message-on-submit.yaml`) |
| The reminder before the due date of an exam | **NOT built** | `lib/letflow/modules/exam/notifications.ex::send_reminders` writes the `exam_reminder` delivery of every active user assignment whose deadline is at most a day ahead, and NOTHING calls it — the module's own moduledoc says so ("the reminder schedule is open") and the map says the same in BP-EXAM-06 |
| The certificate is issued once and is the same one on every later request | **built** | `lib/letflow/modules/exam/certificate.ex::issue_or_get_for_user` — the guard order (ownership, grading pending, submitted, the exam issues certificates, passed) and the idempotent write; the route `POST /exam-sessions/:id/certificate` in `lib/letflow/modules/exam/router.ex::Letflow.Modules.Exam.Router`; the requirement REQ-355 is `status: done` |
| The certificate as a PDF with the signatory block, the QR code and the verification address | **built** | `lib/letflow/modules/exam/certificate_document.ex::render` — the header, the candidate block, the score, the issue date, the signatory block and the footer QR code with the readable verification address; the route `GET /exam-sessions/:id/certificate/download`; the requirement REQ-356 is `status: done` |
| The signatory of the certificate is named by the company | **built on the server, NOT built on a screen** | the two tenant settings `signatory_name` and `signatory_title` are in the closed vocabulary of `lib/letflow/identity/tenant_settings.ex::Letflow.Identity.TenantSettings` (REQ-595, `status: done`); they are captured into the certificate's own branding snapshot at the first issuance (`lib/letflow/modules/exam/certificate.ex::capture_branding_snapshot`) and printed by `lib/letflow/modules/exam/certificate_document.ex::signatory`. No screen of `web/src` names either key: the appearance screen (`web/src/pages/admin/AppearanceSettingsPage.tsx::AppearanceSettingsPage`) carries the company name, the time zone, the brand colour, the logo, the document layout and the module settings, and no field of either signatory key. The only way a tenant sets the signatory is the company configuration bundle — it exports and imports the whole tenant settings map, and the import route needs the tenant-settings permission a tenant administrator holds (`web/src/pages/admin/CompanyConfigBundle.tsx::CompanyConfigBundle` → `lib/letflow/tenant_config_bundle.ex::Letflow.TenantConfigBundle`). Until a tenant does that, the PDF prints the fallback of the module — the company name followed by "Certification Authority" and "Automated Issuance" |
| The certificate can be verified by a person with the QR code | **built** | `GET /api/public/certificate/:handle` with a fresh handle on every download (REQ-592, REQ-357, both `status: done`) and the public page `web/src/pages/VerifyCertificatePage.tsx::VerifyCertificatePage` |
| The candidate gets the certificate from the screen | **built** | `web/src/modules/exam/ExamMyResultsPage.tsx::ExamMyResultsPage` lists the caller's own finished sessions and offers the PDF of a passed one (`web/src/modules/exam/exam.api.ts::examApi`) |
| The question bank screen | **built** | `web/src/modules/exam/QuestionBankPage.tsx::QuestionBankPage` — the questions in a table with the stem in the viewer's locale, the type, the status, the difficulty badge and a stem search that fires on an explicit Search press; it is in the side menu of the platform as the entry `exam.questions` of the module manifest (`lib/letflow/modules/exam/exam.ex::Letflow.Modules.Exam`, the `menu:` key, route `/admin/questions`); the three language labels are in `web/src/modules/exam/examNavLabels.ts::examNavLabels` |
| The question editor: create and edit a question with its answer options | **built, but refused for a plain administrator** | `web/src/modules/exam/QuestionEditorPage.tsx::QuestionEditorPage` — create posts the question and then one answer option per row, edit saves a whole-document PUT with the loaded values of the fields the page does not edit; the requirement REQ-612 is `status: done`. The refusal: the answer-key fields are restricted per user by the install of the module (`lib/letflow/modules/exam/exam.ex::Letflow.Modules.Exam`, the `answer_key_fields` attribute and `lib/letflow/modules/exam/exam.ex::on_install`), the author's own grant row is what lifts the restriction (`lib/letflow/entities/query/field_grants.ex::load_restrictions`), and the authoring write refuses a body that names a restricted field (`lib/letflow/modules/exam/router.ex::authoring_write_point`). A TENANT_ADMIN holds no such grant by default, so the save of an answer option answers 403. The product's own map records the same gap from the dry run: "the administrator is refused (403, restricted fields) when writing is_correct" (`docs/bp/orphans-exam.md`). There is no screen that grants the row: the route that writes it (`POST /entities/restrictions/import`, `lib/letflow/routers/entities.ex::Letflow.Routers.Entities`) has no screen of its own |
| The question bank deletes a question | **NOT built (the screen)** | the write side exists — `DELETE /authoring/:entity_type/:record_id` (`lib/letflow/modules/exam/router.ex::handle_authoring_delete`) — but the question bank screen offers no delete action, and the map row BP-EXAM-01 promises one ("the record is removed (soft delete)"). The delete is reachable only through the generic entity screen of the module (`web/src/pages/entities/EntityCrudPage.tsx::EntityCrudPage`), a different page from the question bank |
| AI drafting of the questions | **NOT built, and outside the outcome** | REQ-600 is `status: pending` and its own precondition (an owner check on the BilimBaga demo) is unanswered. The outcome audited here does not ask for it, so this report proposes no slice for it |

### Why the status is `building` and not `designed`, and not `on_qa`

The dashboard's own `designed` is out of date: two of the three parts named by the outcome are
built, merged and usable on QA. A candidate of the bilimbaga tenant can open the question bank, sit
an exam, be graded, read the result and download the certificate; the certificate carries a signatory
block and a QR code that resolves to a public verification page. A question itself can be written and
saved on the question bank screen; it is the answer option with its correct flag that the server
refuses for a plain administrator (the third reason below).

The item is not `on_qa` either, and the reasons are three, each of them a thing a user would notice
on the first day of use:

- **The reminder does not exist.** REQ-597 names three exam notices — assignment, reminder, result
  — and the middle one has a function and no caller. "Exam notices" is therefore two thirds
  delivered.
- **The e-mail notice reaches nobody.** The code is there and the wording is in three languages,
  but the switch is false in the shipped configuration and Letflow's own mail is not configured on
  QA at all. A candidate who is not looking at the bell sees nothing.
- **The question editor is refused for the person who is supposed to use it.** The answer key is
  restricted per user, a TENANT_ADMIN has no grant by default, and the only writer of that grant is
  an HTTP call with no screen. The question bank screen opens, the question saves, and the answer
  option with its correct flag is refused with a 403.

`accepted` is out of the question for both items: no owner has walked the exam application, and the
owner list of the engine (`state/team.db`, table `owner_list`) holds no item of the exam.

### Slices for the parts that are not built

#### L-13-S1 — The exam reminder is sent on a schedule (buildable)

- **Title:** `The exam reminder is sent: a schedule calls the reminder of the exam module`
- **Acceptance criteria**
  1. An active `user` assignment whose deadline lies ahead of the clock and at most a day away starts one `exam_reminder` delivery; the rules the function already holds stay: a submitted, auto-submitted or grading-pending session of that exam sends nothing, a second delivery for the same assignment sends nothing, and a missing or naive deadline counts as no deadline (`lib/letflow/modules/exam/notifications.ex::send_reminders`).
  2. The schedule runs on the platform's own timer and calls the function of the exam module — no exam word enters the core scheduler; the tenant-scheduled-job route (`/scheduled-jobs`) is the mechanism to check first.
  3. Two runs of the schedule never overlap: the dedupe reads the delivery row the delivery task writes asynchronously, so the caller must not run twice at once.
  4. The delivery is written down like every other delivery (the REQ-584 log), and the switch `exam_notifications_enabled` still governs it.
  5. The tests: a unit test of the caller (an assignment inside the window sends one delivery, one outside sends none, one with a finished session sends none), and the existing test of the function (`test/letflow/modules/exam/notifications_test.exs`) still green.
- **What it needs:** the platform's scheduler, the exam module's own function, the tenant-settings switch, a row of `docs/bp/exam.json` if the map gains a process for it, and a scenario of `test/uat/processes/` that plays it. Nothing from the owner: no new permission atom, no new grant, no key, no money.

Left over: L-13-S1 — The exam reminder is sent on a schedule (buildable)

#### L-13-S2 — The tenant names the signatory of its certificate (buildable)

- **Title:** `The appearance screen carries the signatory name and title of the company`
- **Acceptance criteria**
  1. The appearance screen (`web/src/pages/admin/AppearanceSettingsPage.tsx::AppearanceSettingsPage`) carries the two fields `signatory_name` and `signatory_title`, with the length and character rules the server already enforces (`lib/letflow/identity/tenant.ex::Letflow.Identity.Tenant`), and saves them through the tenant-settings route.
  2. The two fields have their own wording in en, ru and kk (the Kazakh read word by word against the English), and the screen states the plain words of the rule: a name of at most one hundred characters without control characters.
  3. A tenant that has set the signatory sees it on the certificate PDF: the signatory block of `lib/letflow/modules/exam/certificate_document.ex::draw_signatory` prints the name and the title of the company; a certificate issued BEFORE the change keeps the fallback it was issued with, because the signatory is captured into the certificate's own snapshot at the first issuance.
  4. A test of the screen (the save, the refusal of a bad value) and a test of the certificate document (the snapshot's signatory is printed).
- **What it needs:** the appearance screen and its wording file, the tenant-settings API client (`web/src/api/tenantSettings.ts`), and the server rule that already exists. Nothing from the owner.

Left over: L-13-S2 — The tenant names the signatory of its certificate (buildable)

#### L-13-S3 — The question bank deletes a question (buildable)

- **Title:** `The question bank screen deletes a question, and the refusal of a question with children is shown`
- **Acceptance criteria**
  1. The question bank screen (`web/src/modules/exam/QuestionBankPage.tsx::QuestionBankPage`) carries a delete action for a holder of the authoring permission, with a confirmation, and the question disappears from the list after the save.
  2. The delete calls the write route of the module (`DELETE /authoring/question/:record_id`); the soft delete is the module's own (`lib/letflow/modules/exam/authoring.ex::Letflow.Modules.Exam.Authoring`).
  3. A question that still has a live child is refused with the module's own conflict and its reason, in the wording of the screen (en, ru, kk) — the map row BP-EXAM-01 names the refusal (`category_has_children`, `question_has_children`).
  4. The action is hidden for a user without the authoring permission, as the other write actions of the screen are.
  5. A test of the screen (the action, the confirmation, the refusal) and the existing test of the route still green.
- **What it needs:** the question bank screen, its wording file, and the module's own delete route. Nothing from the owner.

Left over: L-13-S3 — The question bank screen deletes a question, and the refusal of a question with children is shown (buildable)

#### L-13-S4 — A screen that grants a person a restricted field (buildable)

- **Title:** `A screen that grants a person the answer key of the exam module (the field grants of the entity subsystem)`
- **Acceptance criteria**
  1. A screen of the tenant administration reads and writes the field grants of the entity subsystem through the route that already exists (`POST /entities/restrictions/import`, the permission `EntitiesRestrictionsManage`), so a tenant administrator can give a named person the `answer_option` field `is_correct` without an HTTP call by hand.
  2. The screen names the restriction and the person in plain words, and states that the grant changes who may see the answer key of every question of the company.
  3. The refusal of the route is shown as it comes (a `user_id` of another tenant's schema is refused with the same answer as an unknown one).
  4. The wording exists in en, ru and kk.
  5. A test of the screen (the grant is written, the second read of the person shows it) and the test of the route (`test/letflow/entities/` and the security probe of the restrictions) still green.
- **What it needs:** the tenant-settings administration area, the entity-subsystem API client, and the permission that already exists. Nothing from the owner. If the owner takes L-13-S6 and gives the answer key to the exam author by default, this screen is not needed for that author — it is still the only way for a company to give the answer key to somebody else (a second examiner, say).

Left over: L-13-S4 — A screen that grants a person the answer key of the exam module (the field grants of the entity subsystem) (buildable)

#### L-13-S5 — The exam notice reaches a real mailbox on QA (needs the owner)

- **Title:** `Turn the exam notices on and give the platform a mail channel on QA`
- **Why it is not buildable:** the code is built and the wording is in three languages; what is missing is not code. The switch `exam_notifications_enabled` is false in the shipped configuration — a deliberate default, so turning it on is a decision about the deployment, not a change. And Letflow's own mail is not configured on QA at all: no mail variable is set, so the adapter is the `Noop` default and every attempt is written down as `skipped` / `adapter_noop` (`docs/testing/uat-mail-trap.md`). That document also says the trap itself cannot serve the adapter today: it advertises neither `STARTTLS` nor `AUTH`, and the adapter is strict about both. A real mailbox needs a real SMTP endpoint and its credentials — a key only the owner can give, and infra that has to change.
- **Acceptance criteria (for the owner and infra to settle, then to do)**
  1. The mail adapter of the QA deployment is a real one, and a delivery attempt of a message reaches the trap (or a mailbox the owner names) instead of being written down as `skipped`.
  2. The switch `exam_notifications_enabled` is on in the deployment, and the rule is written down: is it on for every tenant, or per tenant?
  3. The scenarios of the exam notices (`test/fixtures/uat/scenarios/bilimbaga/`) stop being blocked by the environment and are played once.

#### L-13-S6 — The exam author holds the answer key by default (needs the owner)

- **Title:** `Decide whether the exam author holds the answer key of the company by default`
- **Why it is not buildable:** the exam author is refused today, because the answer-key fields are restricted per user and no role holds the grant. That restriction is the answer key of every question of the company: a person who holds it can read every correct answer through the generic read routes. Whether the author of the questions should hold it by default is a security-model decision and only the owner can take it. The map already names the gap in the same words ("Needs the field restriction to be lifted for the exam author or a tenant without it", `docs/bp/orphans-exam.md`).
- **Acceptance criteria (for the owner to settle, then to build)**
  1. The rule is written into a decision record of `docs/migration/decisions/` with the date and the owner, and the module's answer-key list of `lib/letflow/modules/exam/exam.ex::Letflow.Modules.Exam` names it.
  2. If the author holds the key by default: a TENANT_ADMIN can save an answer option with its correct flag, and a CANDIDATE still cannot read the key — with a negative test for the candidate and for a tenant of another company.
  3. If the author does not: the answer key is granted per person, and the screen of L-13-S4 is the way to do it; the wording of the question editor says so plainly.
  4. The requirement REQ-629 and the rows of `docs/bp/exam.json` follow the rule.

---

## L-14 — BilimBaga exam application already delivered

**Outcome (the engine's row):** "The delivered exam features stay maintained"
**Dashboard status now:** `on_qa`
**True status: `on_qa`** — the delivered exam application is on QA and a user can really use it; the
upkeep the outcome names is only half delivered, and the three gaps below each carry a slice.

| Part of the outcome | Built? | Evidence on `origin/main` |
|---|---|---|
| The delivered exam features are on QA and usable | **built** | the exam module ships with every merge of the trunk; the QA tenant of the exam is `bilimbaga` and it has a real administrator and a real candidate (`test/fixtures/uat/actors.yaml`, the entries `actor-bilimbaga-admin` and `actor-bilimbaga-candidate`); the module's own screens are in the side menu (`lib/letflow/modules/exam/exam.ex::Letflow.Modules.Exam`, the `menu:` key); the map rows of the area are `implemented` except BP-EXAM-02, which is `partial` (`docs/bp/exam.json`) |
| The delivered features are covered by tests | **built** | forty-four test files under `test/letflow/modules/exam/` and twenty-four under `web/src/modules/exam/__tests__/`, covering the session, the scoring, the grading queue, the authoring rules, the certificate, the snapshot, the anti-cheat signal and the question bank and editor of the web side |
| A defect of the exam is found and fixed | **built** | nineteen commits touch the exam module, its pack, its screens or its tests since 15 November 2026, among them the own-record gate of the exam sessions (`lib/letflow/entities/own_record_gate.ex::Letflow.Entities.OwnRecordGate`), the bell entry of an exam assignment and of a result (`lib/letflow/modules/exam/notifications.ex::Letflow.Modules.Exam.Notifications`), the fix of the column promotion of the exam types, and the assignment write route and its screen |
| The delivered features are exercised end to end on QA | **NOT built** | the fourteen process files of the area (`test/uat/processes/BP-EXAM-01`..`BP-EXAM-07`, `BP-EXAM-13`, `BP-EXAM-14` and the five `SEC-EXAM` files) are written, but **no chain of `test/uat/chains/` plays them** — the only exam chain, `test/uat/chains/rc-sec-exam.json`, holds the five security processes alone — and no exam process is in `test/uat/pilot-scenarios.txt`, so the engine's own smoke never plays one. No run of an exam process is recorded in the engine's run store either. The manual walk of the assigned part says the same in its own words: "Nothing here was run" (`docs/uat/exam-assigned-walk.md`) |
| The exam's own security scenario is current | **NOT built** | the scenario `test/uat/processes/SEC-EXAM-04-permission-matrix.json` carries a `blocked_by` marker that names a defect of an older build — "the candidate's own finished-sessions list answered 500 instead of 200 on bilimbaga … Not re-checked on a later build; remove this marker when the defect is fixed". The route is on the trunk (`lib/letflow/modules/exam/router.ex::Letflow.Modules.Exam.Router`, the list route of the caller's own sessions) and the function has its own test (`test/letflow/modules/exam/my_sessions_test.exs`), so the marker is a stale record that keeps a green PASS of that file silent about the step |
| The exam's own requirement entries are closed | **NOT built** | REQ-629 (the orphaned-read proof of the exam answer keys) is `status: in_progress` and its own entry names what is left: "the AC8 review verdicts recorded for the slice" |
| The delivered features work for the person who uses them | **NOT built (one defect)** | the answer-key refusal of L-13: a plain administrator cannot save an answer option, so the question bank of the delivered application does not work for its own author. The slices are L-13-S4 and L-13-S6 |
| The owner has seen the exam application | **NOT built** | the owner list of the engine holds no item of the exam (`state/team.db`, table `owner_list`); no walk of the exam by the owner is recorded |

### Why the status is `on_qa`

The delivered exam application is on QA and a user can really use it: the tenant of the exam exists
with its administrator and its candidate, the module's screens are in the side menu, and the author,
the candidate and the examiner each have their own path. The dashboard's own `on_qa` is right for
that half of the item, and nothing gates it — no switch, no flag.

The outcome of the item is narrower than the availability of the application: it is the promise
that the delivered features **stay maintained**. Three things that promise needs are not true today,
and each of them is a slice below rather than a change of the status:

- nothing plays the exam end to end on QA, so a regression of the delivered features is found by
  nobody (the scenarios exist; no chain and no smoke runs them);
- one of the exam's own security scenarios is blocked by a marker that was never re-checked, so a
  green PASS of that file says nothing about the step it hides;
- one live defect makes a delivered feature unusable for its own author (L-13).

`accepted` is out of the question: no owner has walked the exam application. `in_production` is out
of the question for the whole product: there is no production Letflow yet.

### Slices for the parts that are not built

#### L-14-S1 — The exam's end-to-end processes are played on QA (buildable)

- **Title:** `The exam processes are played on QA: a chain of the area and one run with its verdict`
- **Acceptance criteria**
  1. A chain of `test/uat/chains/` plays the exam processes of the area — BP-EXAM-01..BP-EXAM-07, BP-EXAM-13 and BP-EXAM-14 — on the tenant of their own `dry_run` blocks, and the chain's registry resolves (every entry names a process file, and every process file of the area is in a chain).
  2. The run on QA happens once and its verdict is written down: the run directory, the tenant, the build and the outcome of each step, as the other areas of the product do it.
  3. The steps that the walk of `docs/uat/exam-assigned-walk.md` calls person-only (reading the PDF, the public verification address with a phone camera) are named as not for the runner, in the run's own report.
  4. The leftovers the walk names (an issued certificate, a graded answer and a session have no undo route) are named as leftovers of the run, as the walk says.
- **What it needs:** the chain file, the tenant `bilimbaga` on QA and its actors, and the runner. Nothing from the owner. The QA lock is shared: the run waits its turn.

Left over: L-14-S1 — The exam's end-to-end processes are played on QA: a chain of the area and one run with its verdict (buildable)

#### L-14-S2 — The stale blocker marker of the exam's security scenario is re-checked (buildable)

- **Title:** `The blocker marker of SEC-EXAM-04 is re-checked against the current build and removed`
- **Acceptance criteria**
  1. The step that the marker names — the candidate's own list of finished sessions — is called on the current build and answers 200 with the sessions of the caller alone.
  2. The marker is removed from `test/uat/processes/SEC-EXAM-04-permission-matrix.json` and the description of the file is rewritten to say what the step proved; if the defect is still there, the marker stays and names the new run.
  3. The test of the function stays green (`test/letflow/modules/exam/my_sessions_test.exs`), and the row of the map that repeats the marker (`docs/bp/exam.json`, BP-EXAM-11) is rewritten in the same change.
- **What it needs:** the QA tenant of the exam and one call of the route. Nothing from the owner.

Left over: L-14-S2 — The blocker marker of SEC-EXAM-04 is re-checked against the current build and removed (buildable)

#### L-14-S3 — The exam's own requirement entry is closed (buildable)

- **Title:** `REQ-629 is closed: the review verdicts of its last criterion are recorded`
- **Acceptance criteria**
  1. The review verdicts that REQ-629's AC8 asks for are written down (in the entry of `docs/requirements.yaml`, or in the decision record it belongs to), one per criterion of the slice.
  2. The entry's status moves to `done` in the same change, and the status-history volume of `docs/status/` carries the event with a real UTC timestamp.
  3. The tests of the slice stay green: `test/letflow/modules/exam/own_session_reads_test.exs` and the proof tests of the orphaned reads before and after an uninstall.
- **What it needs:** the review of the slice and the requirement entry. Nothing from the owner.

Left over: L-14-S3 — REQ-629 is closed: the review verdicts of its last criterion are recorded (buildable)

---

## Left over

- **L-13-S1** — The exam reminder is sent on a schedule (buildable): a caller for
  `lib/letflow/modules/exam/notifications.ex::send_reminders`, which today has none.
- **L-13-S2** — The tenant names the signatory of its certificate (buildable): two fields on the
  appearance screen, so the certificate stops printing the fallback of the module.
- **L-13-S3** — The question bank screen deletes a question (buildable): the action, the confirmation
  and the refusal of a question with children.
- **L-13-S4** — A screen that grants a person a restricted field (buildable): the write route of the
  field grants has no screen of its own.
- **L-13-S5** — The exam notice reaches a real mailbox on QA (needs the owner): the switch and a real
  SMTP endpoint, with the mail trap changed to serve the adapter.
- **L-13-S6** — The exam author holds the answer key by default (needs the owner): the security model
  of the answer key is the owner's decision.
- **L-14-S1** — The exam's end-to-end processes are played on QA (buildable): a chain of the area and
  one run with its verdict.
- **L-14-S2** — The stale blocker marker of the exam's security scenario is re-checked (buildable).
- **L-14-S3** — The exam's own requirement entry REQ-629 is closed (buildable): the review verdicts of
  its last criterion.
- **L-14** — nothing else: the delivered exam application is on QA, its tests are on the trunk and its
  defects are being fixed.

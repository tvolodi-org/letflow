# Customization audit — area exam (T-3989, docs only, 3 Dec 2026)

Read at `origin/main` of 3 Dec 2026 (a revision of the product, read with `git show`/`git grep`; no clone). Nothing was run. Processes are those of `docs/bp/exam.md` (BP-EXAM-01..12). Paths are relative to the product root; `file:line` was read on that revision.

## Rule and sources (D-251/D-252)

The CORE of the exam module is the functionality as the books describe it; the tenant customizes it, preferably through a tenant-side point (data, template, grant). A deviation that cannot live in a tenant is stated with the reason and flagged for the owner.

Sources (each clause number UNVERIFIED: I did not open the standards, so none is cited):
1. ISO/IEC 23988:2007, *Code of practice for the use of IT in the delivery of assessments*: assessment parameters (time, attempts, availability, what a candidate may see afterwards) are decided by the assessment owner, not fixed by the delivery system. UNVERIFIED as to clause.
2. 1EdTech QTI 3.0 (assessment item/test model): scoring is declared per item and per test (response processing, outcome processing, item weights, pass rule). UNVERIFIED as to clause.
3. *Standards for Educational and Psychological Testing* (AERA/APA/NCME, 2014): the cut score, the scoring rule and the reporting of results are documented parameters of the test. UNVERIFIED as to clause.
4. ISO/IEC 17024 (certification of persons): a certificate has a validity and a conformity statement set by the certification scheme. UNVERIFIED as to clause (used only for the certificate rows).

## 1. How a tenant customizes today (the mechanisms)

| mechanism | where it lives | who may change it | what it cannot change |
|---|---|---|---|
| Exam record fields (the "exam parameters") | `priv/modules/exam/entity_definitions/exam.json` (fields: status, time_limit_minutes, passing_score_pct, max_attempts, available_from/until, shuffle_questions, shuffle_options, show_answers, on_tab_switch, certificate_enabled); written only by the module through `POST/PUT /api/v1/modules/exam/authoring/:entity_type` (`lib/letflow/modules/exam/exam.ex`, permission `:ExamAuthoringWrite`) | TENANT_ADMIN (the module's `role_grants` name only CANDIDATE, `lib/letflow/modules/exam/exam.ex`, so authoring and grading come from the TENANT_ADMIN all-tenant clause of `lib/letflow/api/authorization.ex`) | adding a field to the exam type: the definition ships with the module pack and the record rejects unknown keys |
| Question bank content: categories (tree), tags, questions, answer options, question versions | same authoring route, types in `Authoring` (`lib/letflow/modules/exam/authoring.ex`) | TENANT_ADMIN | question types (single, multiple, true/false, likert, short text: `lib/letflow/modules/exam/scoring.ex`) and scoring rule of each |
| Exam composition: sections, question rules (pool, count, tags), manual questions | types `exam_section`, `exam_question_rule`, `exam_question_rule_tag`, `exam_manual_question`; resolved by `lib/letflow/modules/exam/question_set_resolver.ex` | TENANT_ADMIN | the selection algorithm (random draw from the pool, two independent shuffles) |
| Assignment of an exam to an audience | `exam_assignment` records; read by `Session.check_assigned/3` (`lib/letflow/modules/exam/session.ex`) | TENANT_ADMIN through the authoring route's code path `Authoring.create_assignment/2` (`lib/letflow/modules/exam/authoring.ex`); no write route or screen yet (see `backlog-sharpened-exam.md`, E1/E2) | audience kinds (all, user, group, org_unit) |
| Anti-cheat reaction to a tab switch | exam field `on_tab_switch` = log / warn / submit; read fresh from the exam at each signal (`lib/letflow/modules/exam/anti_cheat.ex`) | TENANT_ADMIN per exam | a count threshold, an escalation ladder; the debounce (5 s) is an application setting of the operator, `lib/letflow/modules/exam/anti_cheat.ex`, not of a tenant |
| Mail texts of the module: `exam_assigned`, `exam_reminder`, `exam_result` | key, placeholders and default text in `lib/letflow/notification_templates/registry.ex`; a tenant stores its own wording with `NotificationTemplates.put/7` (registry moduledoc, lines 1-22); recipients' locale picks the row | TENANT_ADMIN (template route of the tenant-admin area) | adding a key, adding a placeholder (a key lives in the code registry) |
| Certificate branding | branding captured once at first issue into the certificate's own `branding_snapshot` (`lib/letflow/modules/exam/certificate_document.ex`; `Certificate.capture_branding_snapshot/1`) | tenant branding settings, before the first issue | the layout of the document; the fallback app name "Letflow" (`lib/letflow/modules/exam/certificate_document.ex`) |
| Who may do what | permissions in `lib/letflow/modules/exam/exam.ex`; CANDIDATE grants `lib/letflow/modules/exam/exam.ex` | the platform ships it; tenant role design for the module permissions is UNVERIFIED (not traced here) | see gap G7 |
| Public certificate verification base URL | env `CERTIFICATE_VERIFY_BASE_URL`, `router.ex` | the operator, not the tenant | — |

The module has no process definition (`pack.json`: `"definitions": []`, BP-EXAM-08), so there is no process the tenant can edit as a workflow, no number series, no unit list and no status list of its own: the statuses are fixed enums (exam: draft/active/archived; session: see `session.json`; show_answers: never/after_completion/after_all_attempts).

## 2. Customization points per process

### BP-EXAM-01 Write the question bank
- Points: category tree and tags (free data), question text/options (localized kk/ru/en), question version lineage. Who: TENANT_ADMIN (authoring write).
- Cannot change: question types; per-question points (always 1.0, G2); the refusal rules (cycle, lineage, has_children) which are core.

### BP-EXAM-02 Build an exam
- Points: every exam field of table 1; sections and rules; certificate on/off per exam. Who: TENANT_ADMIN.
- Cannot change: the pass rule form (a single percentage, G1); show_answers has no effect today (G3); no per-exam attempt cooldown (G5).

### BP-EXAM-03 Find and start an exam
- Points: the audience (assignment data), the availability window and attempt limit of the exam. Who: TENANT_ADMIN writes, CANDIDATE only reads.
- Cannot change: the order of checks (assignment, status, window, attempts, open session: `lib/letflow/modules/exam/session.ex`); the 100-row default page (`lib/letflow/modules/exam/session.ex`).

### BP-EXAM-04 Sit the exam and submit
- Points: time limit (`lib/letflow/modules/exam/session.ex`), shuffles (`lib/letflow/modules/exam/session.ex`), tab-switch policy.
- Cannot change: auto-submit at expiry, the scoring of each type (G2), resume rules of a reloaded page.

### BP-EXAM-05 Grade short-text answers
- Points: none in the tenant except who is a TENANT_ADMIN. The permission `:ExamGradingWrite` is not granted to any other role by the module (`lib/letflow/modules/exam/exam.ex`).
- Cannot change: the mark scale (the max of a short-text answer is 1.0, `lib/letflow/modules/exam/scoring.ex`), a rubric, a second grader.

### BP-EXAM-06 Results and certificate
- Points: `certificate_enabled` per exam, branding snapshot, the `exam_result` mail text.
- Cannot change: certificate validity and layout (G4); what the candidate sees of the answers (G3).

### BP-EXAM-07..12 Security processes
- No tenant point by design. The refusals, the managed-type write ban and the cross-tenant checks are core invariants (INV-1, INV-2, INV-5 of `docs/agents/instructions/security-invariants.md`) and must not be customizable. The role matrix is shipped in `lib/letflow/modules/exam/exam.ex`.

## 3. Gaps: hard-coded in core, configurable in the books

Each gap: the behaviour with file:line, the books' view, the three options (A a customization point in a tenant, B a module setting, C a core change) and a recommendation.

**G1. The pass rule is one percentage of the whole exam.**
Code: `passed = percentage >= passing_threshold`, `lib/letflow/modules/exam/scoring.ex`; the threshold is the exam's `passing_score_pct`.
Books: QTI outcome processing and the Standards (sources 2, 3) allow a cut score per test and conditions per section (all sections must reach a minimum). UNVERIFIED as to clause.
Options: A — a per-section minimum field in `exam_section` data (tenant-side data, the rule stays in core); B — a module setting "section minimum applies"; C — a general rule engine in core (too large).
Recommendation: A, as an optional field on `exam_section` read by `score_session`; one change, no new permission. Not urgent: no tenant has asked.

**G2. Question points and the multiple-choice formula are fixed.**
Code: every question has max score 1.0 (`lib/letflow/modules/exam/scoring.ex`, `145-160`); multiple choice is (correct − wrong) / correct, floored at 0 (`lib/letflow/modules/exam/scoring.ex`).
Books: QTI item weights and response-processing templates (source 2): the author gives points per item and chooses the partial-credit mode. UNVERIFIED as to clause.
Options: A — a `points` field on the question (data the tenant fills, default 1.0); B — a module setting "multiple-choice mode": strict, partial, penalty; C — keep as is.
Recommendation: A for points (the exam total already divides by `total_max_score`), B for the mode with the current formula as the default. The two are separate changes; flag to the owner that BilimBaga results stored before the change must stay valid (the snapshot, `snapshot.ex`, already freezes the exam at start, so a new session only).

**G3. `show_answers` is stored and edited but nothing reads it.**
Evidence: `git grep show_answers origin/main -- lib/letflow/modules lib/letflow/routers` finds no reader; hits are the entity definition, the builder screen (`web/src/modules/exam/ExamBuilderPage.tsx`) and seed fixtures. A tenant admin believes the setting works.
Books: source 1 treats the feedback shown to a candidate after the test as an assessment-owner parameter.
Options: A — n/a (the reader is core); B — the field is already the setting, a reader is missing; C — core change: the result route returns correct answers per the policy.
Recommendation: C (small) or remove the field from the builder; FLAG FOR THE OWNER: today the setting misleads. Needs a defect or requirement; I did not open one.

**G4. Certificate has no validity and no template.**
Code: certificate document is rendered by core (`certificate_document.ex`), fallback app name "Letflow" (`:126,:210`); no validity or expiry field was found in `certificate.ex` (grep for valid_until/validity/expires found nothing there).
Books: ISO/IEC 17024 (source 4): a certificate states its validity and issuer. UNVERIFIED as to clause.
Options: A — tenant text blocks (issuer name, statement) as a stored template with allow-listed placeholders, like the mail templates; B — module setting "validity in months" per exam; C — core change in the document.
Recommendation: B for validity (an exam field `certificate_valid_months`, null = no expiry) plus A for the issuer text. Two changes; flag: the verification page must then answer "expired" for an old certificate, which is a public (non-tenant) surface.

**G5. Retake rules are only a count.**
Code: `check_attempts_exhausted` counts finished sessions against `max_attempts` (`lib/letflow/modules/exam/session.ex`). No waiting time between attempts.
Books: source 1 lists retake conditions as owner parameters. UNVERIFIED as to clause.
Options: A — an exam field `retake_wait_hours`; B — module setting for the tenant default; C — none.
Recommendation: A, one field read in the same check.

**G6. Anti-cheat is a three-way switch.**
Code: `on_tab_switch` only (`lib/letflow/modules/exam/anti_cheat.ex`); debounce is an app setting, not tenant (`lib/letflow/modules/exam/anti_cheat.ex`).
Options: A — an exam field "submit after N switches"; B — tenant setting for the debounce; C — keep.
Recommendation: A, if a pilot asks. Low priority. Not a book matter beyond source 1's "invigilation parameters".

**G7. Examiner role cannot be separated from the administrator.**
Code: `role_grants` lists CANDIDATE only (`lib/letflow/modules/exam/exam.ex`); `:ExamGradingWrite` and `:ExamAuthoringWrite` come only with the TENANT_ADMIN clause. BP-EXAM-05 says "today a tenant administrator".
Books: source 3 separates test development, administration and scoring duties. UNVERIFIED as to clause. NIST RBAC (ANSI INCITS 359-2004) separation of duty: clause UNVERIFIED.
Options: A — a tenant-defined role that holds the grading permission (whether the platform lets a tenant grant a module permission to a custom role was NOT traced: UNVERIFIED); B — a module role EXAMINER with `ExamGradingWrite` only in `role_grants`; C — none.
Recommendation: B (a core change with a permission-matrix move and a module version bump). FLAG FOR THE OWNER: it touches access (roles) — an owner decision, not mine.

**G8. Notification kinds are code-registered; some have no producer.**
Code: three keys in `registry.ex`; `notifications.ex` says `assigned/2` and `send_reminders/2` have no caller yet (assignment write path and reminder job absent). A tenant can reword a mail that is never sent.
Options: A — tenant stores the text (exists); B — a reminder lead-time setting (days before deadline); C — build the producers (backlog E1/E3 of `backlog-sharpened-exam.md`).
Recommendation: C first (the producers), then B for the lead time.

## 4. What cannot live in a tenant (flag for the owner)

- G3 reader and G7 role: core and access, owner decision.
- Certificate verification page (G4): public, outside every tenant.
- Security rules of BP-EXAM-07..12 and the single-writer rule for the 17 managed types: not customizable by design.
- Anything that adds a field to a module record type: the entity definitions ship with the module pack, so every "field" option above (G1, G2, G4, G5, G6) is in fact a module change with a version bump, even if the value is tenant data. The owner may prefer tenant-extensible definitions; that is a platform question not decided here.

## 5. Order I recommend

G3 (misleading setting) → G8 producers → G2 points → G5 → G4 → G1 → G7 (owner) → G6.

Checked: every `file:line` above was read on the revision named at the top; short-form `lib/letflow/modules/exam/exam.ex`, `lib/letflow/modules/exam/scoring.ex`, `lib/letflow/modules/exam/session.ex`, `lib/letflow/modules/exam/anti_cheat.ex`, `registry.ex`. Not verified: standard clause numbers (none cited), tenant role grants for module permissions (G7).

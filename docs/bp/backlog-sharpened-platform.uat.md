# Platform sharpened backlog: acceptance outlines (T-4026)

Docs only, D-194: no QA calls, scenario changes or product changes. These are plans, not executed results.
Source revision: `origin/main` = `386a01c1003f7eb90ac8881c9e64d3a54bd92a64`.
Input: `docs/bp/backlog-sharpened-platform.md`, the final verdict of each NOTE FOR section.
READY set: T-3802, T-3772, T-3774. T-3801 and T-3770 require a row change;
T-3771, T-3773, T-3803 and T-3804 are in the already-delivered table. They are excluded.
T-3802 remains conditional on the merged T-3801 API; this page does not lift that prerequisite.

<!-- Scope: bpm-default for platform reads; qoimeks-qa2 for tenant permission checks; isolated local fixtures for writes. No new tenant or realm is asserted to exist.
Actors: roster actors only, mapped below; live login and provisioning are UNVERIFIED, explicit future-run preconditions.
Host and screens: routes checked in source; no host contacted under D-194. The process metrics screen is planned, not an existing screen.
Data: all values come from the fixture or answer captured during the future run; no seed counts. Missing metrics fixtures block execution.
Executable: tables specify actor, action and check; browser and local harness gaps are explicit, not claimed executable JSON.
Dry run: not run; D-194 forbids QA execution for this documentation task. -->

## Reading and interpretation rules

Runner models read: `test/uat/processes/BP-PLATFORM-09-event-retention.json` (all steps and cleanup)
and `test/uat/processes/BP-PLATFORM-24-definition-drives-execution.json` (whole scenario, including cleanup).
Use their actor / do / expect / save / cleanup structure when a later task writes JSON.
Each row below is a separate step; its **says** is the business explanation for the eventual runner record.
Technical bindings belong outside the business action, after the table. No new scenario identifier is reserved.
`present` proves a key exists even if its value is empty or null; it never proves a number or a nonempty list.
Every proposed use below explicitly explains this in says. Compare list entries by name, not catalogue position.

Actors (from `test/fixtures/uat/actors.yaml:12`, `:149`, `:161`):

| Alias | Roster actor and actual login | Tenant / role | Use |
|---|---|---|---|
| platform administrator | actor-platform-admin; admin-user | bpm-default / PLATFORM_ADMIN | Retention screen, mail-control setup |
| company administrator | actor-qoimeks-qa2-admin; qoimeks-qa2-admin | qoimeks-qa2 / TENANT_ADMIN | Planned tenant metrics; refusal on platform retention |
| storekeeper | actor-qoimeks-qa2-storekeeper; qoimeks-qa2-storekeeper | qoimeks-qa2 / STOREKEEPER | Permission refusal |
| unsigned caller | runner's anonymous sentinel, not a login | none | Missing-credential refusal |

Live actor login is a precondition, not evidence supplied by this review. Local tests simulate these access states;
they do not impersonate a live account. Do not grant a company user PLATFORM_ADMIN to make a step possible.
Sources: `docs/roles.md:16` and `:53`; `lib/letflow/api/authorization.ex:2163` and `:2173`:
the platform catch-all has explicit exceptions; TENANT_ADMIN's catch-all is tenant-scope only.
Decision source opened: `docs/migration/decisions/0046-admin-scopes-and-role-charter.md`, D1–D5,
separates platform authority from each company's administration; D9 defers cross-company support access.
Four-eyes is assessed per item below; none of these three items introduces an approval task.

Practice sources opened for this review:

- [Testing Library, Guiding Principles](https://testing-library.com/docs/guiding-principles/): exercise rendered user interactions. This supports the screen checks below.
- [Martin Fowler, Mocks Aren't Stubs](https://martinfowler.com/articles/mocksArentStubs.html): distinguish checking state from checking collaborator calls; use controlled collaborators for the local acceptance cases.

These sources guide test design, not production access or retention rules. Dumas and Meszaros book passages in
the input remain UNVERIFIED here; no chapter or conformance claim is added. D-251/D-252 direction comes from
the task: core follows established practice; prefer tenant customization, without making that preference absolute.

## T-3802 — company administrator reads process performance

Source acceptance: input NOTE T-3802 (a–e), `docs/bp/backlog-sharpened-platform.md:39`.
Classification: a report screen and read function, not a routed business process. Core aggregates and renders;
the user selects the period. No new production policy or working-calendar rule is decided here.
Status: PLANNED / blocked for execution by the T-3801 contract and the new screen.
Source search: `rg --files web/src` filtered for `process.*metric|metric.*process` found no matching file;
`web/src/router.tsx:176` mounts the existing MetricsPage and is not evidence of the proposed report.
Do not drive that existing page as if it were the new one. Bind the new route and permission from the merged build.

Preconditions: provisioned logins above; new tenant-read permission proven from its merged grants; isolated local
fixture with completed cases of two processes and differing periods, plus an empty period. Record their names,
start/end times, counts and expected aggregates from that fixture. Use actual service answers for display comparisons.
If that fixture or a second-tenant dataset is absent, mark the relevant step BLOCKED-by-environment; a fixture task
for T-3801/T-3802 must land first. No new live actor or shared-tenant history is fabricated.

| Step / actor | Business action | Check and says |
|---|---|---|
| Sign in / company administrator | Sign in to the company and open process performance. | Correct tenant; allowed navigation and report. says: I see my company's process performance for the selected period. |
| Read / company administrator | Read the report and its period. Save the returned rows for comparison. | One row per returned process; displayed count, median and p90 equal the answer in the selected language. says: These values describe the returned processes and period; they are not baseline totals. |
| Change period / company administrator | Select each offered period in turn. | A new read uses the chosen period and the display replaces the previous rows, matching the corresponding answer. says: Changing the period changes the report being read. |
| Languages / company administrator | View the populated and empty report in English, Russian and Kazakh. | All new keys resolve and numbers follow the locale. says: The same report remains understandable in each supported language. |
| Empty / company administrator | Open a fixture period without completed cases. | Empty list and explicit empty display; no invented zero median. `present` may check the list key, followed by equality to an empty list. says: The list key is required, but this period deliberately has no rows. |
| Loading and error / company administrator | Delay a local report answer, then supply an error. Retry with a valid answer. | Loading, error and recovered content are distinguishable; stale rows are not passed off as the failed period. says: I can tell whether this report has loaded or failed. |
| No permission / storekeeper | Open the report directly with the unprivileged session; separately attempt its read. | Navigation hidden; direct route redirects as specified by the input; server refuses the read, with no report data. says: My warehouse role cannot read this administrative report. |
| No sign-in / unsigned caller | Attempt the report read without signing in. | Refused with 401 under the planned API acceptance. says: A report requires a signed-in caller. |
| Other tenant / company administrator | Read the company report with the local second-tenant dataset populated differently. | Only the signed-in company's fixture contributes; foreign process names and values absent. Compare to the first fixture answer. says: Another company's history does not alter my company's result. |
| Maximum / company administrator | Read the largest supported period and result fixture declared by the merged API contract. | All returned rows rendered, no silent omissions; any documented boundary refusal is a separate call. says: This is the supported boundary, measured from the published contract rather than an invented limit. |

Bindings and gaps: the input specifies period options 7 and 30 days, but no response field names, new route,
permission atom or maximum period/row cap is settled here. Resolve these from T-3801 before JSON is written;
never invent an above-cap status for this page. The maximum case is BLOCKED until that boundary is specified
(or the build explicitly documents no cap). The current runner has no browser step or local fixture injection
(`scripts/uat/runner.py:97`); UI formatting, navigation, localization and loading need browser/component tests.
API equality is expressible once the answer contract exists; percentile derivation from timestamps needs a local
expected-data harness. Four-eyes: not applicable to a read; do not invent a self-approval refusal.
Cleanup: read cases change nothing; discard local fixtures, restore the initial locale and period in the browser.

## T-3772 — platform administrator sees safe retirement feedback

Source acceptance: input NOTE T-3772 (a–e), `docs/bp/backlog-sharpened-platform.md:59`, plus REQ-377
(`docs/requirements.yaml:28060`) and `lib/letflow/design/req377-history-retirement-screen.md` (scope and async fanout).
Classification: administrator screen over a system maintenance job; no human approval sequence is introduced.
Core retirement rules remain unchanged; no tenant customization is added by a test-only item.
Status: local component-test outline; **never start a real retirement on shared QA**. The existing BP-PLATFORM-09
deliberately leaves start, no-eligible conflict and outcomes to backend tests because retirement cannot be undone.

Preconditions: local rendered page with controlled access and hook answers, isolated query client and router.
Capture the fixture's oldest eligible month, protected count, tenant count, retirement id and outcome rows at setup.
Do not make up history in the acceptance environment. Screen binding: `web/src/router.tsx:211`.

| Step / actor | Business action | Check and says |
|---|---|---|
| Summary / platform administrator | Sign in in the local session and open history retirement. | Month and both counts match the fixture, including legitimate zero counts; loading resolves to content. says: I see the eligible month and the recorded protected-history and company counts. |
| Empty / platform administrator | Open the same screen with no eligible month. | No-eligible state and disabled action; no start call. `present` may check the nullable month key, then require null. says: The month key is present but deliberately empty; there is nothing eligible to retire. |
| Start conflict / platform administrator | With an initially eligible summary, request retirement while the local collaborator answers no eligible month. | Start-error feedback appears without a crash or a successful retirement panel. says: Retirement did not start; I can still use the screen. |
| Finish / platform administrator | Request retirement from a fresh fixture; observe running, then completed status. | Returned id identifies the displayed run; summary is invalidated and refreshed from the after-answer. says: I see the run finish and the summary updates from the new answer. |
| No permission / storekeeper | Open the screen in the local unprivileged session. | Redirect to instances and no authorized retirement action. says: This screen is outside my role. |
| Other tenant / company administrator | Open the platform screen from the company's local session; separately test the server refusal in its existing isolated router test. | Tenant administration grants no platform retention authority; server answers fixed 403 without history disclosure. says: Managing my company does not permit retiring every company's history. |
| No sign-in / unsigned caller | Attempt the summary read in the isolated router test. | 401, no summary. says: Without a sign-in I cannot read the platform summary. |
| Status refusal / platform administrator | Open a saved retirement view while its local status read returns permission denied. | Permission-denied boundary, no outcome data. says: This run's details are unavailable to my current session. |
| Maximum / platform administrator | Render all outcomes in the largest supported local fixture. | Every supplied row and count appears; no numeric cap is asserted. says: The screen accounts for every company outcome supplied by this run. |

Proof bindings: summary fields and empty text `web/src/pages/admin/event-retention/EventRetentionPage.tsx:39`;
disabled action `:213`; start errors `:190` and `:231`; refresh on completed or failed `:173`; redirect `:184`;
outcome rows `:146`. `web/src/hooks/useEventRetention.ts:41` polls running status.
Start conflict is the page's mutation error, **not** the status boundary: `web/src/utils/classifyError.ts:20`
maps status-read 401/403 to permission-denied and 409 to stale-version. Do not assert that the page displays "409".
Server source: `lib/letflow/routers/event_retention.ex:97` (no eligible month), `:113` (nullable summary).
Four-eyes: no approval gate in this screen or start handler; do not expect a second administrator or self-refusal.
Maximum gap: no numeric maximum is specified by the input; this is full-fixture coverage, not a capacity certification.
Runner gaps: no browser rendering, hook mocking, query-invalidation spy or deterministic local status transition.
These checks belong in the requested Vitest test; an API runner read alone cannot prove them.
Cleanup: unmount, clear the local query client and mocks; local retirement answers create no persistent record.

## T-3774 — a no-mail assertion cannot pass when observation is broken

Source acceptance: input NOTE T-3774 (a–e), `docs/bp/backlog-sharpened-platform.md:69`.
Classification: test-runner function, not a business process. Core observation stays in the runner;
the tenant's outbound allow-list is the customization point exercised by the notification scenario.
Status: assertion kind already implemented; sharpened acceptance still has mismatches listed below.
Use a local trap and runner subprocess tests for acceptance, with isolated definitions/mailboxes for integration.
The platform administrator alias is needed only for definition/allow-list setup; mail observation itself is local
test machinery, not a new user permission. Record recipient, subject and observation window from the run's inputs.

| Step / actor | Business action | Check and says |
|---|---|---|
| Positive control / platform administrator | Sign in locally, allow the fixture's destination and run the notification example. | `wait_mail` finds this run's recipient and subject before any absence assertion. says: Delivery to the allowed destination proves the observer is connected. |
| Empty / platform administrator | Run the notification example with its fixture destination disallowed, then observe the trap. | `assert_no_mail` watches the entire declared window and succeeds only with no match. Require `absent` equals true, not just a present key. says: No matching delivery was observed throughout this bounded window. |
| Matching mail / platform administrator | Repeat the observer check with a matching mail preloaded locally. | Step fails and the run does not pass. says: A matching message disproves the claim that no mail arrived. |
| Unrelated mail / platform administrator | Supply a different recipient or subject in the local trap. | No false failure; the full window is still watched for the target match. says: Other messages do not count as this run's delivery. |
| Missing input / platform administrator | Validate separate outlines missing the recipient and missing the observation window. | Both refused before observation under the sharpened acceptance. says: An incomplete observation plan cannot establish absence. |
| Broken observer / platform administrator | Use an unreachable or unusable local trap address. | Error, never an absence pass; no recipient, message body or credential leaks in evidence. says: An unreadable mailbox gives no evidence that mail was absent. |
| Masking / platform administrator | Review success and failure artifacts from the local cases. | Raw recipient and encoded recipient absent; masked address allowed. says: The evidence explains the result without disclosing the recipient. |
| No permission / storekeeper | Attempt to add the local fixture's outbound destination; separately read the list as company administrator. | First call 403; the administrator's before/after entries are identical. says: My warehouse role cannot change where the company sends notifications. |
| No sign-in / unsigned caller | Attempt the outbound list read without signing in locally. | 401 without destination entries. says: A caller must sign in before reading outbound permissions. |
| Other tenant / company administrator | Read the company outbound list while a different list is populated for the platform tenant in the isolated fixture. | Only the signed-in company's entries are returned, compared with its captured fixture list. says: Another tenant's allowed destinations are not my company's permissions. |
| Maximum / platform administrator | Use the largest observation window permitted by the runner's documented contract. | Bounded completion and whole-window observation; do not invent a cap. says: The observation uses the contract's boundary, not an unbounded wait. |

Observer has no application authz route; the refusal rows exercise its integration setup, not a fabricated mail permission.
Technical bindings: outbound list read and add use the existing GET and POST `/api/v1/outbound-destinations`;
add body takes `channel` and the fixture's `destination`. Policy is `OutboundDestinationsManage`
(`lib/letflow/routers/outbound_destinations.ex:34`, `:41`); tenant prefix comes from scoped options (`:102`).
STOREKEEPER's core grants exclude that atom (`lib/letflow/api/authorization.ex:2353`); TENANT_ADMIN has it
through its tenant-scope catch-all. The other-tenant read succeeds with own data; it is not a refusal request.
Four-eyes: not applicable to mail observation; no extra approver is required by this item.
Current implementation: `scripts/uat/runner.py:2766` watches the trap and errors on unreadable results;
`:2798` returns the absence boolean; `:3998` validates the step. Tests exist at
`scripts/uat/tests/test_wait_mail.py:304` (empty, unrelated, matching, unreadable and missing-subject cases).
`scripts/uat/check_processes.py:434` checks recipient/subject but only validates a window **if supplied**.
**Acceptance gap:** missing `within_s` is currently accepted and defaults to 5 seconds (`scripts/uat/runner.py:2781`).
Keep the required refusal above; do not rewrite acceptance to bless the default.
**Integration gap:** BP-PLATFORM-24 C6 (`test/uat/processes/BP-PLATFORM-24-definition-drives-execution.json:1026`)
proves no mail after removing the mail node, not after disallowing its domain. B7 supplies the earlier positive
control, but does not turn C6 into the required denied-domain case. Preserve both distinct expectations.
**Maximum gap:** no finite upper observation-window limit is specified by this item; do not invent one.
**Runner gaps:** existing mail kinds express positive and negative observation. They cannot themselves assert that
a child runner failed, measure its elapsed time or inspect all its redacted artifacts; local subprocess tests must.
Cleanup: remove only this run's local messages, definitions and destination entries, restoring the initial allow-list;
reuse BP-PLATFORM-24's per-run cleanup pattern. Never remove another session's messages or permit list entries.

## Review corrections and handover

EXPECTATION CORRECTIONS: 4 — existing metrics page is not the planned report; start-conflict feedback is not the
status boundary; no-mail kind already exists but missing-window refusal is unimplemented; C6 is removed-node absence,
not denied-domain absence. These are measured corrections from the opened source, not product fixes in this task.
No new UI label is asserted: actions use business descriptions. Retention's existing English literals were read in
the page, but no i18n catalogue claim is made for them. Metrics labels remain planned until the build supplies keys.
No production-access, money or cross-tenant rule is assumed. All future write cases use local controlled fixtures.
This page is an outline only: JSON schema/static-scenario checks and QA preflight are not evidence of its execution.

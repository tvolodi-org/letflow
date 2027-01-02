# Item audit L-06 — "Notifications to users"

**The item.** L-06 of the Letflow dashboard (the portfolio's `ROADMAP.md`, the Letflow table, row
`L-06`): "Notifications to users (REQ-584)", area `core`, the state the dashboard gives it
`design` (the task's wording: `designed`), the open task it names `T-0919`.

**The outcome audited.** "Users get notified of assigned work and results".

**Read at.** The product's `origin/main` = `336841128` (2 January 2027) — the tree this branch is
cut from and the tree this page ships with. Every part below is read in the code, the screens, the
business-process map and the requirement file; nothing is taken from the dashboard's own state or
from the wording of a document.

**Sources used.** `docs/requirements.yaml` (REQ-563, REQ-584, REQ-597, REQ-800, REQ-815),
`docs/bp/tenant-admin.json` (BP-TENANT-ADMIN-24, BP-TENANT-ADMIN-26), `docs/bp/exam.json`
(BP-EXAM-06), the screens under `web/src`, the UAT files under `test/uat` and `test/fixtures/uat`.

**The vocabulary of the table.** `built` — the code and the screen are on the trunk.
`built, off by default` — the code is there but a switch keeps it off, so a user gets nothing.
`NOT built` — the code or the screen is missing.

## The parts of the outcome

| # | Part of the outcome | State | Evidence |
|---|---|---|---|
| 1 | The in-app notice that work was assigned to me | built | The assignment writes the bell row after the commit: `lib/letflow/tasks.ex::notify_assigned` → `lib/letflow/user_notifications.ex::notify` (kind `task_assigned`; REQ-584 and REQ-800). Read: `lib/letflow/routers/me.ex::handle_list_notifications` and `lib/letflow/routers/me.ex::handle_read_notifications`. Screen: `web/src/components/layout/NotificationBell.tsx::NotificationBell` in the shell (`web/src/components/layout/AppShell.tsx::AppShell`), with en/ru/kk texts. Map: BP-TENANT-ADMIN-24 (state `implemented`). A stock count writes its own row too (`lib/letflow/modules/stock/counts.ex::issue`, kind `count_assigned`); a problem report writes six kinds (`lib/letflow/problem_reports/status.ex::notify`). |
| 2 | The e-mail copy of that notice | built, off by default | `lib/letflow/notifications.ex::after_assignment` → `lib/letflow/notifications.ex::deliver_assignment_copy` → `lib/letflow/notifications.ex::deliver_task_assigned`: one mail per committed (re)assignment and one row in the delivery log. Two gates stand in front of it: the company setting `notifications.email_copy` (absent = off) and the user's own opt-out (`lib/letflow/user_preferences.ex::email_opt_out?`). On QA the mail adapter is the Noop one, so every attempt is written down as `skipped`/`adapter_noop` and nothing leaves the platform (`docs/testing/uat-mail-trap.md`). |
| 3 | The in-app notice of a result | NOT built | The closed list of kinds holds `task_assigned`, `count_assigned` and the six `problem_report_*` kinds (`lib/letflow/user_notifications.ex::Letflow.UserNotifications`); there is no kind for a result and no producer — the result of a finished session is written only as a mail (`lib/letflow/modules/exam/notifications.ex::result`). The screen has no text for such a kind either (`web/src/components/layout/notificationMessages.ts::notificationMessages`). |
| 4 | The e-mail of a result | built, off by default | `lib/letflow/modules/exam/notifications.ex::result` sends the `exam_result` mail after a session is scored. The application switch is false in the shipped configuration (`config/config.exs::exam_notifications_enabled`), so the UAT scenarios of the exam notifications are blocked by the environment (`test/fixtures/uat/scenario-env-limitations/bilimbaga-exam-notifications-2-result-message-on-submit.yaml`). |
| 5 | A reminder before the due date of assigned work | NOT built (the exam); built, off by default (the assets) | The exam reminder function exists and nothing calls it (`lib/letflow/modules/exam/notifications.ex::send_reminders`; the map says the same in BP-EXAM-06). The asset expiry reminder is wired into the platform's own hourly sweep (`lib/letflow/modules/assets/assets.ex::reminder_function` → `lib/letflow/modules/assets/reminders.ex::sweep`) but its switch is false (`config/config.exs::asset_notifications_enabled`). The customs-conclusion warning has no switch and runs (`lib/letflow/modules/stock/conclusion_reminders.ex::sweep`). |
| 6 | The wording of the message in the language of the company | built | Ten registered keys, each with its own texts in en, ru and kk (`lib/letflow/notification_templates/registry.ex::Letflow.NotificationTemplates.Registry`; REQ-563 and REQ-815). The company overrides a key, previews it and removes it through `lib/letflow/routers/notification_templates.ex::Letflow.Routers.NotificationTemplates`; the screen is `web/src/pages/admin/NotificationTemplatesPage.tsx::NotificationTemplatesPage` (nav item "Notification templates", permission `NotificationTemplatesManage`), with the browser scenario `test/uat/browser/BP-TENANT-ADMIN-26-notification-templates-ui.json`. |
| 7 | My own switch: I do not want the e-mail copy | NOT built (the screen) | The server holds the key `notifications.email` ("on"/"off") and reads it (`lib/letflow/user_preferences.ex::Letflow.UserPreferences`, `lib/letflow/user_preferences.ex::email_opt_out?`); the settings screen of the user offers only the layout of the document (`web/src/pages/me/MySettingsPage.tsx::MySettingsPage`). The key `notifications.email` occurs nowhere in `web/src`. |
| 8 | The company's switch: the company turns the e-mail channel on | NOT built (the screen) | The key `notifications.email_copy` is an allowed key of the tenant settings (`lib/letflow/identity/tenant_settings.ex::Letflow.Identity.TenantSettings`) and the server checks it (`lib/letflow/identity/tenant.ex::validate_email_copy`); it is set through the tenant-settings route. No screen of `web/src` names the key. |
| 9 | The administrator reads what was sent | NOT built (the screen) | The route is there (`lib/letflow/routers/notification_deliveries.ex::Letflow.Routers.NotificationDeliveries`, `GET /api/v1/notification-deliveries`, permission `:NotificationTemplatesManage`, newest first, at most 100 rows, an optional status filter), but no screen reads it: the templates page itself says that the delivery log is a later part (`web/src/pages/admin/NotificationTemplatesPage.tsx::NotificationTemplatesPage`). |
| 10 | A message the process itself sends | built (not a notification of a user) | The notification step of the designer sends a registered template to an address the running instance resolved, over the mail channel or the file channel: `lib/letflow/notification_steps/dispatcher.ex::Letflow.NotificationSteps.Dispatcher` and `lib/letflow/engine/notify_step_runner.ex::Letflow.Engine.NotifyStepRunner`. The recipient is an address, not a user of the company, so this part stands outside the outcome audited here. |

## The true status

**`on_qa`.**

- The in-app half of the outcome is usable on QA today. The bell and its two routes are on the
  trunk that QA runs, and nothing gates them — no flag, no company switch, no adapter. A user of a
  QA tenant sees "A task was assigned to you" (en/ru/kk) when work is assigned to them, and can
  mark the entry read.
- It is not `accepted`: no owner walk and no UAT run of the bell is recorded. The scenario files
  exist (`test/fixtures/uat/scenarios/tenant-administration/notification-bell-1-task-assigned-badge-list-link.yaml`
  and its neighbours), but no chain of `test/uat/chains/` plays them, and the delivery scenario is
  listed as a standing gap in `docs/uat/gap-sidecar-audit.md`.
- It is not `in production`: Letflow has no production deployment (the dashboard says so itself).
- The e-mail half of the outcome is **not** on QA. The mail adapter of the QA deployment is the
  Noop one, so every attempt is written down as `skipped`/`adapter_noop` and nothing leaves the
  platform (`docs/testing/uat-mail-trap.md`); the company switch `notifications.email_copy` is off
  by default besides.
- The dashboard's own state (`design`) is out of date. The requirement the item names (REQ-584) is
  `done` on the trunk, and the item is in use on QA — but much of the outcome (a result in the app,
  a reminder, a mail that arrives) is not there.

## The slices

One slice per part that is NOT built. A slice that needs the owner (a decision only the owner can
make, a new grant, a real key or money) is marked **needs the owner** and is not buildable here.

### S1 — The bell entry for a result

**Left over: the bell entry for a result (the in-app notice of a finished piece of work).**

*Acceptance criteria.*

1. A new kind in the closed list of `lib/letflow/user_notifications.ex::Letflow.UserNotifications`
   (the kind of the exam result), with one text per language in
   `web/src/components/layout/notificationMessages.ts::notificationMessages` (en, ru, kk — the
   Kazakh read word by word against the English), and a link of the kind that opens the candidate's
   own results.
2. The row is written after the outcome of the session is committed, next to the mail of the same
   event (`lib/letflow/modules/exam/notifications.ex::result`), and it carries the session id as its
   reference.
3. The row is written for the candidate of the session and for nobody else; the bell lists the rows
   of the caller only (the INV-5 test of the bell holds).
4. A click on the row marks it read, as the other kinds do.
5. A test: after a scored session the candidate's bell carries the new kind and another user's bell
   does not; a test of the three language texts.
6. The slice states in its own words whether the entry follows the application switch
   `exam_notifications_enabled` — the entry is not a mail, so the slice's decision is that it does
   not — and says why.

*What it needs.* Nothing from the owner: no new permission atom, no new grant, no key, no money.
The only open point is the switch question of criterion 6, which the slice settles itself.

### S2 — The reminder of assigned work that is due

**Left over: the reminder of assigned work that is due (the exam reminder gets its caller).**

*Acceptance criteria.*

1. The exam module declares the platform's generic reminder hook in its manifest
   (`lib/letflow/modules/exam/exam.ex::Letflow.Modules.Exam`, the key `reminder_function`) and
   answers the sweep the way the assets module does (`lib/letflow/modules/assets/reminders.ex::sweep`).
2. The sweep calls `lib/letflow/modules/exam/notifications.ex::send_reminders` with the clock of the
   sweep; the cadence of the platform holds (at most one pass per hour per tenant,
   `lib/letflow/scheduler/module_reminder_sweep.ex::Letflow.Scheduler.ModuleReminderSweep`).
3. The window and the dedupe of the existing function stay as they are: the deadline inside the next
   twenty-four hours, one reminder row per assignment whatever its status.
4. The sweep writes nothing while the module's own switch is off.
5. A test with a fake clock: one pass sends one reminder for the assignment whose deadline is due
   and none for an assignment whose candidate has a finished session or whose deadline is not due.

*What it needs.* Nothing from the owner: no new permission, no grant, no key, no money. The
application switch `exam_notifications_enabled` stays off by default — turning it on is a deploy (an
operator step), not a build.

### S3 — The administrator reads the delivery log

**Left over: the administrator reads the delivery log (the screen of what was sent).**

*Acceptance criteria.*

1. A panel (on the notification templates page, or a page of its own in the same place of the menu)
   lists the rows of `GET /api/v1/notification-deliveries`: the template key, the locale, the
   recipient user id, the status, the reason, the trigger reference and the time; newest first, at
   most 100 rows.
2. The status filter of the route is a control of the screen; an unknown status answers 422 and the
   screen shows the fixed text of the server, never the text of the answer.
3. The panel is shown only to a caller holding `NotificationTemplatesManage`; the nav entry and the
   guard of the route agree.
4. The panel shows no field the row does not hold: no address, no subject, no body.
5. The states of the panel: loading, empty, error with a retry; the texts in en, ru and kk.
6. A browser scenario of the panel under `test/uat/browser/`, in the format of the driver.

*What it needs.* Nothing from the owner: the route and the permission are already declared
(`lib/letflow/routers/notification_deliveries.ex::Letflow.Routers.NotificationDeliveries`), so
there is no new route, no new permission atom, no grant, no key and no money.

### S4 — My own switch of the e-mail copy

**Left over: my own switch — the e-mail copy of the bell, on the settings screen of the user.**

*Acceptance criteria.*

1. The settings screen of the user (`web/src/pages/me/MySettingsPage.tsx::MySettingsPage`) carries
   one control: the e-mail copy of the bell on or off, saved through `PUT /api/v1/me/preferences`
   with the key `notifications.email` ("on" or "off"), which the server allows
   (`lib/letflow/user_preferences.ex::Letflow.UserPreferences`).
2. The control shows the stored value of the user ("on" when the key is absent) and says in plain
   words what it does.
3. The texts of the control are in en, ru and kk (the catalogue of the page), the Kazakh read word
   by word against the English.
4. The screen keeps its own states (loading, saving, write error, success) and the control it
   already carries is untouched.
5. A test: the control reads the stored value of the server and saves the other one; a test of the
   three language texts.

*What it needs.* Nothing from the owner: the route is the self-service route of the user
(`lib/letflow/routers/me.ex::handle_put_preferences`), so there is no new permission atom, no new
grant, no key and no money.

### S5 — The company's switch of the e-mail channel

**Left over: the company's switch — the e-mail channel of the company, on the settings screen of the
tenant administrator.**

*Acceptance criteria.*

1. A screen of the tenant administrator names the switch `notifications.email_copy` and saves it
   through the tenant-settings route; the screen reads the stored map first and sends every key back
   (the rule of the settings screens of the product).
2. The switch says in plain words what it does: with it off no e-mail copy of the bell goes out,
   while the in-app entry always does.
3. The refusal of the server (a value that is not true or false) is shown as the fixed text of the
   server, not as the text of the answer.
4. The texts are in en, ru and kk.
5. A test: the screen sends the value and reads the stored one back; a test of the three language
   texts.

*What it needs.* Nothing from the owner: the key is an allowed key of the tenant settings
(`lib/letflow/identity/tenant_settings.ex::Letflow.Identity.TenantSettings`) and the route and its
permission are the existing ones, so there is no new grant, no key and no money.

### S6 — The mail of the platform reaches a mailbox on QA — **needs the owner**

**Left over: the mail of the platform reaches a mailbox on QA (the smtp adapter of the QA
deployment) — needs the owner.**

*Acceptance criteria.*

1. The QA deployment runs the smtp adapter: `LETFLOW_MAIL_ADAPTER=smtp` and the SMTP variables of
   the deployment are set; the trap offers STARTTLS and AUTH; `scripts/mail_adapter_check.sh` ends
   with `ready:`.
2. A mail to an `@uat.letflow.internal` address is readable with `scripts/mail_trap.sh subject
   <address>`; nothing leaves the host.
3. An assignment in a company whose `notifications.email_copy` is true writes a delivery row of
   status `sent` (not `skipped`/`adapter_noop`).
4. The UAT scenarios of the exam notifications stop being blocked by the environment (the switch of
   the exam module is a step of its own).

*What it needs.* The owner and infra: the credentials of the SMTP, the change of the mail trap
(STARTTLS and AUTH) and the deployment file. The request to infra is already written in
`docs/testing/uat-mail-trap.md`; nothing in this repository can grant it. **This slice is not
buildable by the team.**

## What this report does not claim

- It reads the code of the trunk, not a running QA instance: whether the QA deployment runs this
  trunk is the operator's fact, not one this page can see.
- The state of the mail adapter on QA is the state the platform's own page recorded on 21 November
  2026 (`docs/testing/uat-mail-trap.md`); nothing in the tree has changed it since.
- It claims nothing about the parts of the outcome the platform has not built yet: no feature is
  proposed here that the outcome does not ask for.

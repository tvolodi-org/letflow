# The browser scenario format of the UAT runner

Owner, PM 8 Dec 2026: "UAT is the UAT runner, a robot, testing like an end user in the browser, automatic."
This page is the format a business analyst writes WITHOUT CODE. It is a specification: the driver that plays it
is a build task (section 7); nothing here runs yet. Process row: BP-PLATFORM-48 in docs/bp/platform.json.

Read at origin/main, 8 Dec 2026 (every pointer was opened):
- the API scenario format: test/uat/processes/BP-PLATFORM-01-register-tenant.json (fields `id`, `bp_entry`, `title`,
  `description`, `tenant`, `inputs`, `dry_run`, `outputs`, `steps`, `cleanup`, `defaults`, `platform_residue`,
  `residue_check`; a step has `id`, `actor`, `says`, `do`, `expect`, `save`, and optionally `requires`, `skip_if`,
  `poll`; values are templated `${var}`);
- the browser leg: project/scripts/uat_browser.sh of the TEAM repository, not of the product (header lines 1-45 and line 158: ONE named Playwright spec per run,
  chosen by `UAT_BROWSER_SPEC`, QA only, the platform administrator's saved state, one verdict line, no retry);
- the two specs: web/tests/e2e/pilot-register-tenant-start-qa.e2e.spec.ts and
  web/tests/e2e/pilot-register-tenant-full-form-qa.e2e.spec.ts (T-4272);
- the form: web/src/pages/tasks/TaskDetail.tsx (label of a field lines 310 and 323, test id `form-field-<name>` line 327,
  button test id `task-complete-button` line 260, success toast `toast.success(m.done[kind])` line 200),
  web/src/pages/tasks/tenantDataHints.ts and the texts in web/src/pages/tasks/taskMessages.ts (en line 137, ru 191,
  kk 245), the field titles in lib/letflow/platform_processes/definition_v4.ex:47-53;
- the menu: web/src/components/layout/AppShell.tsx:92 (`Tenants`), the entry label `Register tenant` of
  definition_v4.ex (`@entry`, en; ru and kk are in the same block).

## 1. What a browser scenario is

ONE file. The API steps prepare and clean the data (the same persona session as the API format); the UI steps are
what a person does on the screen. A UI step is a normal step (same fields as the API format: `id`, `actor`, `says`,
`requires`, `skip_if`, `save`, `poll`) with a `ui` list in place of `do`. A step has `do` OR `ui`, not both.

```
{ "id": "U3", "actor": "admin", "says": "The operator fills the form and completes it.",
  "ui": [ {"fill": {"Slug": "${slug}"}}, {"click": "Complete"}, {"expect_text": "Task completed"} ] }
```

Header of the file (in addition to the API header): `"mode": "browser"`, `"language": "en"` (en, ru or kk: the
language of the user's interface; the driver sets it before the first step, so every visible text below is in THIS
language), `"viewport": "1440x900"`.

## 2. The verbs (one element of the `ui` list = ONE verb)

| verb | form | what the robot does |
|---|---|---|
| `open` | `{"open": "/tasks"}` or `{"open": "menu:Register tenant"}` | goes to a route, or clicks the menu entry with that VISIBLE label |
| `fill` | `{"fill": {"Slug": "${slug}"}}` | types into the field whose label the user sees; `${vars}` allowed; then checks the field shows the value |
| `select` | `{"select": {"Language": "English"}}` | picks the option whose shown text it is (only for a real drop-down; see note below) |
| `click` | `{"click": "Complete"}` | clicks the button or link with that visible text; `{"click": {"id": "task-complete-button"}}` only when the text is not unique |
| `check` / `uncheck` | `{"check": "Notify the administrator"}` | sets a checkbox by its label |
| `expect_text` | `{"expect_text": "Task completed"}` | a sentence the user must see (waits until it appears) |
| `expect_not_text` | `{"expect_not_text": "The action failed"}` | a sentence the user must NOT see |
| `expect_visible` | `{"expect_visible": "Tenants"}` | a text (heading, label, button) is on the screen |
| `expect_row` | `{"expect_row": "${slug}"}` | a list or table row contains this text |
| `expect_readable_refusal` | `{"expect_readable_refusal": "Hostname"}` | under the field with this label a plain sentence appears; it is never the generic "The action failed" and is longer than a few words |
| `screenshot` | `{"screenshot": "after-fill"}` | an extra named picture (see 4) |
| `save` | `{"save": {"slug_seen": "row:${slug}"}}` | keeps a text the user saw in a variable for a later step (`row:<text>` = the text of that row; `text:<label>` = the text next to a label) |

Note on `select`: today the registration form draws Tenant type and Invitation language as plain text boxes, even
though the definition lists their allowed values (TaskDetail.tsx:321-340 renders every non-boolean, non-number field
as a text input; the lists `test|production` and `ru|kk|en` are in definition_v4.ex:52-53). So a scenario of today
uses `fill` for them; `select` is for a screen that has a real drop-down. This is also a finding for the form owner.

## 3. Rules

1. FIND BY WHAT THE USER SEES. A field is found by its visible label, a button or link by its visible text, in the
   language the scenario names. A required field shows a trailing " *" (TaskDetail.tsx:323); the robot ignores it.
   A test id is allowed only when the text is not unique on the screen, and the step says why in `says`.
2. WAIT FOR SOMETHING A USER SEES. Every wait is for a text, a row or a heading. No fixed sleeps. The bound of a
   wait is `wait_s` on the step (default 30).
3. NO SECRETS IN THE PICTURES. Password inputs and inputs marked as secret are masked in every picture, as the
   problem-report picture does (web/src/lib/problemReport/screenShot.ts). A value of a password or token is never in
   `save`, the failure line or the report.
4. NAMES ARE CHECKED AGAINST THE CATALOGUE. A label or text written in a scenario must exist in the screen's
   message catalogue in that language (web/src; the task screen: taskMessages.ts). The check step greps it.
5. API steps stay for setup and cleanup. A UI step never calls the API to "make it pass".

## 4. The picture and the failure line

- A screenshot is taken AFTER EVERY STEP automatically; its name is the step id (`U3.png`), kept with the run
  directory like the other run files. Extra `screenshot` verbs add named ones (`U3-after-fill.png`).
- When a step fails the robot writes ONE line: `step <id> | verb <verb> | expected <what> | saw <the text the user
  saw instead: the visible error, else the nearest heading>`. One line, no value of a password or token, no stack.
  It is also the `error` of the run's verdict line.

## 5. The example: register a tenant, in full

File: test/uat/browser/BP-PLATFORM-01-register-tenant-ui.json (on main since T-4349; read it, it is the authority; the
block below is its shape, checked against the real screen and web/tests/e2e/pilot-register-tenant-full-form-qa.e2e.spec.ts
on 10 Dec 2026). Actor `admin` = the platform administrator of the platform tenant. The inputs of the run: `slug` (a
throwaway `uat-tmp-<id>`, generated), `hostname_suffix` (default `letflow.qa.bizdala.com`).

- U1 open the menu entry `Register tenant`; the labels `Slug` and `Administrator e-mail` are visible.
- U2 fill all six visible fields (Slug, Name, Hostname = `<slug>.<suffix>`, Administrator e-mail = `<slug>@gmail.com`, Tenant
  type = `test`, Invitation language = `en`). `Realm ID (leave empty to have one made)` is left empty on purpose.
- U3 click `Complete`; the text `Task completed` is visible and `The action failed` is not.
- U4 (API, polled every 5 s for 150 s) `GET /api/v1/tenants/${slug}` saves `$.idp_realm_id`: the tenant record has its realm
  only after the process bound it, which is the last provisioning step. This is the scenario's proof of "provisioning done"
  (the Playwright spec reads the instance status; the driver has no instance id of a form started by a click).
- U5 open `Tenants` (menu), the row `${slug}` is visible (polled every 5 s for 60 s).
- U6 start the form again with the reserved slug `admin`; `expect_readable_refusal: Slug` (the text under the field).
- cleanup: deactivate, then purge, both must answer 200 (a purge answer other than 200 FAILS).

Facts checked against the REAL screen (these were UNVERIFIED in the first version of this page):
- The success text `Task completed` is `done.other` (taskMessages.ts:110): `TaskDetail.tsx:doComplete` uses
  `m.done[kind] ?? m.done['other']`, and the kind of the `tenant_data` node is not post/approve/reverse, so it is `other`.
  The button text is `Complete` (taskMessages.ts:108).
- The refusal lands UNDER THE FIELD, not as a toast: `tenantDataRefusal` (tenantDataHints.ts) returns {field, text}, which
  TaskDetail passes to `Field error=`; `Field` ties it to the input with `aria-describedby`, which is where the driver's
  `expect_readable_refusal` looks. A reserved slug reads `This id is reserved. Choose another one.` (taskMessages.ts:157).
- The administrator address is on gmail.com and its domain is NOT opened on the mail allow-list first: the notice may be
  refused as a warning and the registration still ends COMPLETED (T-4343, T-4347 variant of the Playwright spec).
- Row timing: the row is read by U5 after U4 saw the realm bound, so it is there at once; the poll stays as a safety net. The
  row was NOT observed on a live QA by this task (no QA run in the implement step); the first nightly verdict settles it.
- U6 starts a second instance of the form that nobody completes; the refused instance stays started (the Playwright spec
  cancels such instances through the API; the driver has no instance id to do that). Residue to watch in the first runs.

### 5b. A mail step and a fresh-browser actor (T-4362, scenario BP-PLATFORM-01-first-admin-ui.json)

- A step may have `mail` in place of `do` or `ui`: `{"mail": {"to": "${slug}@gmail.com", "subject": "Your workspace account",
  "save": {"first_password": "^Temporary password: (.+)$"}}}` (with `poll`). It reads the QA Mailpit
  (http://127.0.0.1:8025 through the user tunnel qa-mailtrap-tunnel.service) with GET ONLY (the client refuses any other
  method; test: web/tests/unit/uatBrowserMail.test.ts), takes the newest mail to that recipient that arrived after the run
  started, and keeps the first group of each pattern in a variable. A variable whose name says password/secret/token is
  redacted from every line. If the tunnel is down the scenario is NOT RUN before any tenant is made.
- An actor with `"login": "blank"` and `"base": "https://${slug}.${hostname_suffix}"` is a fresh browser on that address with no
  login; its `ui` steps do the sign-in and the first password change themselves (the labels are the identity provider's own).

## 6. Files and how the leg gets them

- Folder: test/uat/browser/ (new; test/uat/processes/ is untouched). Name: `<BP-ID>-<name>.json`, one process row
  per file, the same `bp_entry` rule as the API files.
- Today the leg takes ONE Playwright spec (`UAT_BROWSER_SPEC`, uat_browser.sh:158). The change: the leg also takes
  a scenario file or a list (`UAT_BROWSER_SCENARIO=<file>[,<file>...]` or a list file `test/uat/browser/list.txt`),
  runs the generic driver spec on each, prints ONE verdict line per file in the smoke's format, and keeps the
  per-step pictures in the run directory. It stays QA only and never retries.

## 7. The column `browser_scenario`

Every owner-facing form or screen row of the BP docs gets the field `browser_scenario` in docs/bp/<area>.json:
`"no"` or `"yes: test/uat/browser/<file>.json"`. In this change it is filled for the platform area:
BP-PLATFORM-48 and BP-PLATFORM-01 = `yes: test/uat/browser/BP-PLATFORM-01-register-tenant-ui.json`; every other row of every other
area is `no` BY DEFAULT and is listed by the generator of the list (build task 5). What the catalog check must learn
(build task 5): a row with a screen form must carry the field; a `yes` must name a file that exists (the same rule as
`scenario`); the generated page gets a column `browser scenario`.

## 8. Build tasks for the operator to queue (in order)

1. `uat browser: the generic driver spec (reads a browser scenario file, plays the verbs, label-first, waits for
   visible text, screenshot per step, masked secrets, the one-line failure line) and the guard that a scenario file
   obeys this page (verbs known, no sleeps, labels exist in the catalogue)`.
2. `uat_browser.sh: take a scenario file or a list (UAT_BROWSER_SCENARIO), one verdict line per file, pictures kept
   in the run directory, QA only, no retry`.
3. DONE (T-4349): `browser scenario 1: tenant registration (section 5) with its cleanup`.
4. `browser scenario 2: the maintenance request (BP-MAINTENANCE-01 and -09: report a fault, see it in the list)`.
5. `browser scenario 3: the approval route (BP-PLATFORM-39: start, the approver sees the task, approves)`.
6. `catalog: the browser_scenario field (check_catalog.py and bp_doc.py learn it; default no; generated list)`.
7. `form owner: Tenant type and Invitation language as real drop-downs in the generic task form` (finding, section 2).

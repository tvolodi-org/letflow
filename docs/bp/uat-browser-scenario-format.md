# The browser scenario format of the UAT runner

Owner, PM 8 Dec 2026: "UAT is the UAT runner, a robot, testing like an end user in the browser, automatic."
This page is the format a business analyst writes WITHOUT CODE. It is a specification: the driver that plays it
is built (T-4348; section 7 lists what is left). Process row: BP-PLATFORM-48 in docs/bp/platform.json.

Read at origin/main (ab73ea4ef), 22 Dec 2026 (every pointer was opened and re-read in the tree the branch
carries; the pointer of `done.other` was re-pointed by the trunk in 653aa0340 and the pointers of the form
were re-pointed again here, after the trunk moved `TaskDetail.tsx`). T-4482 added the verb `expect_row_order`
(section 2 and section 5d); T-4485 added the verb `expect_value_shape` (section 2) and the `data-secret` rule
of section 3, and re-pointed the pointers of the form, of the texts and of the menu that the moves of the
trunk had left behind (the trunk re-pointed the same lines in 653aa0340); T-4937 added the verb `upload`
(section 2 and section 5e):
- the API scenario format: test/uat/processes/BP-PLATFORM-01-register-tenant.json (fields `id`, `bp_entry`, `title`,
  `description`, `tenant`, `inputs`, `dry_run`, `outputs`, `steps`, `cleanup`, `defaults`, `platform_residue`,
  `residue_check`; a step has `id`, `actor`, `says`, `do`, `expect`, `save`, and optionally `requires`, `skip_if`,
  `poll`; values are templated `${var}`);
- the browser leg: project/scripts/uat_browser.sh of the TEAM repository, not of the product (header lines 1-45, the
  variables of the run lines 97-119, the named spec line 190: ONE named Playwright spec per run, chosen by
  `UAT_BROWSER_SPEC`, or the generic driver with one scenario file of `UAT_BROWSER_SCENARIO_FILE` (T-4279), QA only,
  the platform administrator's saved state, one verdict line, no retry);
- the two specs: web/tests/e2e/pilot-register-tenant-start-qa.e2e.spec.ts and
  web/tests/e2e/pilot-register-tenant-full-form-qa.e2e.spec.ts (T-4272);
- the form: web/src/pages/tasks/TaskDetail.tsx (the label of a field with its trailing " *" for a required field
  line 345, the test id `form-field-<name>` lines 338 and 350, the button test id `task-complete-button` line 268,
  the success toast `toast.success(m.done[kind])` line 210),
  web/src/pages/tasks/tenantDataHints.ts and the texts in web/src/pages/tasks/taskMessages.ts (the button the robot
  clicks `complete`: en 135, ru 212, kk 289; the success text `done.other`: en 137, ru 214, kk 291; the generic
  failure `errGeneric`: en 163, ru 240, kk 317; the action labels `actions`: en 136, ru 213, kk 290), the field
  titles in lib/letflow/platform_processes/definition_v4.ex;
- the menu: web/src/components/layout/AppShell.tsx (`Tenants`), the entry label `Register tenant` of
  definition_v4.ex (`@entry`, en; ru and kk are in the same block);
- the verbs of this page: web/tests/e2e/uat-browser/format.ts (`VERBS`, the list the guard test reads) and
  web/tests/e2e/uat-browser/driver.ts (`playVerb/7`, the driver that plays them).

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
| `upload` | `{"upload": {"Drop an .xlsx file here": {"name": "users.xlsx", "from": "generated:xlsx-users"}}}` | attaches a file to the control the scenario names: the robot puts the bytes it GENERATES from the kind into the file input behind the control (see 5e) |
| `expect_text` | `{"expect_text": "Task completed"}` | a sentence the user must see (waits until it appears) |
| `expect_not_text` | `{"expect_not_text": "The action failed"}` | a sentence the user must NOT see |
| `expect_visible` | `{"expect_visible": "Tenants"}` | a text (heading, label, button) is on the screen |
| `expect_row` | `{"expect_row": "${slug}"}` | a list or table row contains this text |
| `expect_row_order` | `{"expect_row_order": ["${first}", "${second}"]}` | the rows that hold these texts stand in this order among themselves (the rows between them may be any); see 5d |
| `expect_readable_refusal` | `{"expect_readable_refusal": "Hostname"}` | under the field with this label a plain sentence appears; it is never the generic "The action failed" and is longer than a few words |
| `expect_value_shape` | `{"expect_value_shape": {"id": "tenant-first-admin-password", "pattern": "^\\S{8,}$"}}` | a value of the right shape is shown in the element with that test id: the robot reads the value, checks the shape and forgets it — the value itself never reaches a line, a note or a picture (T-4485) |
| `screenshot` | `{"screenshot": "after-fill"}` | an extra named picture (see 4) |
| `save` | `{"save": {"slug_seen": "row:${slug}"}}` | keeps a text the user saw in a variable for a later step (`row:<text>` = the text of that row; `text:<label>` = the text next to a label) |
| `record_text` | `{"record_text": "the sign-in page"}` | keeps the WORDS of the page the user is looking at as TEXT of the run (see 4b): the host of the address bar and the visible text (the headings, the field labels, the button texts). The value of a password field is not text and never in it; every secret the run knows is masked out of it |

Note on `record_text`: the argument is the NAME of the note, not a text the user must see: it is not checked against the
catalogue. The verb never fails and never waits: it records what is on the screen at that moment, so it belongs AFTER
the fields of the page are filled and BEFORE the button of the page is pressed (the page changes after the press).

Note on `select`: today the registration form draws Tenant type and Invitation language as plain text boxes, even
though the definition lists their allowed values (web/src/pages/tasks/TaskDetail.tsx renders every non-boolean, non-number field
as a text input; the lists `test|production` and `ru|kk|en` are in lib/letflow/platform_processes/definition_v4.ex). So a scenario of today
uses `fill` for them; `select` is for a screen that has a real drop-down. This is also a finding for the form owner.

Note on `expect_value_shape` (T-4485): it names the element by its TEST ID, because a secret has no visible text of its
own to look for; the step says why in `says`. The value is read, checked against the pattern and forgotten: it is
never in a `save`, never in a line of the log and never in a note. The element that holds it carries `data-secret` in
the screen (the convention of `web/src/lib/problemReport/screenShot.ts`), so every picture of the run masks it, and the
run masks every value it sees marked that way in its lines and its notes. A value of another shape fails the step with a
line that names the SHAPE and not the value.

Note on `upload` (T-4937): the step carries NO file. It names the control the file is attached to, the file NAME the
browser sees and the KIND of the bytes (`generated:<kind>`); the driver generates the bytes (section 5e), so a run never
attaches a file of the repository and never the data of a person. A kind the driver does not know, a name of another
type than the kind and a step that carries bytes are all refused by the validator before the run starts.

Note on the variables of the run (T-4414): besides `inputs` and the saved values, every run has `run_id` (a throw-away
value), `previous_month_year` and `previous_month` (the month before the day of the run, for example `2026` and `11`): an
API step of a screen that opens the month before today names that month in its path without a calendar date in the file.

## 3. Rules

1. FIND BY WHAT THE USER SEES. A field is found by its visible label, a button or link by its visible text, in the
   language the scenario names. A required field shows a trailing " *" (web/src/pages/tasks/TaskDetail.tsx); the robot ignores it.
   A button of the page may carry a COUNT BADGE after its label ("All Tasks 50" -- the count is a badge inside the
   button, web/src/pages/tasks/TaskInboxPage.tsx); the user calls the button by its label, so the robot tolerates the badge. The
   EXACT text always wins (the menu entry "My Tasks" is never the filter button "My Tasks 35"), and a menu entry
   carries no badge.
   A test id is allowed only when the text is not unique on the screen, and the step says why in `says`.
2. WAIT FOR SOMETHING A USER SEES. Every wait is for a text, a row, a heading or the order of the rows. No fixed
   sleeps. The bound of a wait is `wait_s` on the step (default 30).
3. NO SECRETS IN THE PICTURES. Password inputs and inputs marked as secret are masked in every picture, as the
   problem-report picture does (web/src/lib/problemReport/screenShot.ts). A value of a password or token is never in
   `save`, the failure line or the report. A screen that shows a secret as TEXT (the one-time password of a first
   administrator, T-4485) marks the element with `data-secret`, so the picture masks it, and the run masks the value
   in its lines and its notes as well.
4. NAMES ARE CHECKED AGAINST THE CATALOGUE. A label or text written in a scenario must exist in the screen's
   message catalogue in that language (web/src; the task screen: taskMessages.ts). The check step greps it.
5. API steps stay for setup and cleanup. A UI step never calls the API to "make it pass".

## 4. The picture and the failure line

- A screenshot is taken AFTER EVERY STEP automatically; its name is the step id (`U3.png`), kept with the run
  directory like the other run files. Extra `screenshot` verbs add named ones (`U3-after-fill.png`).
- When a step fails the robot writes ONE line: `step <id> | verb <verb> | expected <what> | saw <the text the user
  saw instead: the visible error, else the nearest heading>`. One line, no value of a password or token, no stack.
  It is also the `error` of the run's verdict line.

## 4b. The WORDS of the run (a text annotation, not a picture)

A picture shows a screen; it does not tell the reader WHAT the screen said. The run keeps TEXT beside the pictures:

- the `record_text` verb records the host of the address bar and the visible text of the page (the headings, the field
  labels, the button texts) as an annotation of the run (the report holds it) and as a line of the log. The value of a
  password field is not text, so it is never in it; every secret the run knows (a variable whose name says so, an
  actor's password) is masked out of it;
- a `mail` step records the subject of the mail and the first twelve lines of its body, with the one-time password
  masked out of them.

So the reader of a run gets the WORDS of the identity provider's pages (the sign-in page, the password-change page) and
of the invitation mail, and not a picture whose text cannot be read.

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
- U5 open `Tenants` (menu), fill `Search` with `${slug}` (the list holds twenty tenants per page, so the new one is not on
  the first), the row `${slug}` is visible (polled every 5 s for 60 s).
- U6 start the form again with the reserved slug `admin`; `expect_readable_refusal: Slug` (the text under the field).
- cleanup: deactivate, then purge, both must answer 200 (a purge answer other than 200 FAILS).

Facts checked against the REAL screen (these were UNVERIFIED in the first version of this page):
- The success text `Task completed` is `done.other` (web/src/pages/tasks/taskMessages.ts): `TaskDetail.tsx:doComplete` uses
  `m.done[kind] ?? m.done['other']`, and the kind of the `tenant_data` node is not post/approve/reverse, so it is `other`.
  The button text is `Complete` (web/src/pages/tasks/taskMessages.ts).
- The refusal lands UNDER THE FIELD, not as a toast: `tenantDataRefusal` (tenantDataHints.ts) returns {field, text}, which
  TaskDetail passes to `Field error=`; `Field` ties it to the input with `aria-describedby`, which is where the driver's
  `expect_readable_refusal` looks. A reserved slug reads `This id is reserved. Choose another one.` (web/src/pages/tasks/taskMessages.ts).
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
- The words of those identity pages are kept as text (section 4b): the sign-in page and the password-change page are
  recorded with `record_text` (after their fields are filled, before their button is pressed), so the run says what the
  person saw instead of showing a picture whose text cannot be read.

### 5c. An API step that must HOLD something (T-4507, scenario BP-PLATFORM-01-first-admin-ui.json)

- `expect.status` says which status the answer must carry. `expect.json` says what the answer must HOLD: a map of a
  path of the answer to the value at it. A path names a list item by its KEY, never by its position
  (`$.installed_modules[?module_id=org].module_id`), so a list that grows cannot move a read.
- The `save` of an API step is a path of the same kind, and the reader of a `save` is the same reader
  (`readPath` over `jsonPath`): it names a list item by its KEY the same way
  (`$.items[?node_name=uat-sr13-node-a1].id`). A path that COUNTS a list item (`$.items.0.id`) names nothing: the
  step fails with "no such field" instead of reading a row by its place (T-4482).
- A path that the answer does not carry FAILS the step, and the one failure line names what is missing:
  `step U9 | verb do GET /api/v1/me/modules | expected org, locations, catalog_items, stock | saw missing: locations,
  catalog_items, stock`. The values of the paths that are there are not shown, only what is missing.
- The reader of the answer is `jsonPath`/`jsonVerdict` of web/tests/e2e/uat-browser/format.ts; the driver plays them in
  `apiStep`. The guard (web/tests/unit/uatBrowserFormat.test.ts) holds every scenario file of test/uat/browser/ against
  the rules of this page.
- The example: the four default modules of a fresh tenant, read after its first administrator signed in. The route
  lists the ACTIVE modules of the tenant only, so a module that is NOT ACTIVE for this tenant is absent and the step
  is red. The example tenant is registered from the OPERATOR route, which since T-4525 installs the default modules
  too (the registration writes the operator row, the marker of the install, so the platform step
  `tenant.install_default_modules` installs the four for it): the example's step is played and it reads the four by
  their id.

### 5d. The order of the rows (T-4482, scenario BP-TENANT-ADMIN-32-task-list-filter-and-sort.json)

- The verbs of section 2 could name a row (`expect_row`) but not its PLACE, so a scenario could not say that a sort really
  moved the rows. `expect_row_order` names the rows whose order the run knows: the rows that hold these texts stand in
  this order among themselves. The rows between them may be any, so a scenario names only the rows whose relative order
  it can state (the order of a completed task against an open one) and leaves the rest out.
- The argument is a LIST of at least two non-empty texts (`{"expect_row_order": ["${first}", "${second}"]}`); the
  validator refuses anything else, so a scenario that names one row or a text that is not a string never reaches the
  browser.
- The texts are the DATA of the rows (the name of the task or of the process of the run), not labels of the screen, so
  they are not checked against the message catalogue.
- The verb WAITS for the order. The list of the screen RELOADS after the click that changed the order (the server owns
  the order), so the rows of the screen are the rows of the data a moment later: the driver reads the rows again until
  they stand in that order, or the bound of the step (`wait_s`) is over. It never sleeps.
- The failure line names the two rows and the order that was expected:
  `step U28 | verb expect_row_order | expected "uat-sr13-node-a1" above "uat-sr13-node-b1" | saw "uat-sr13-node-b1" is above "uat-sr13-node-a1"`.
- The reader is the driver (web/tests/e2e/uat-browser/driver.ts, the case `expect_row_order`): it reads the rows of the
  table of the screen (`tbody tr`), finds the row that holds each text and compares the places of the rows.

### 5e. Attaching a file (T-4937)

Three screens of the tenant administration take a file: the import of the users (a workbook), the logo of the company
(an image) and the bundle of the configuration (a JSON file). The verb `upload` attaches a file to them.

- The step names the CONTROL the file is attached to, the file NAME the browser sees and the KIND of the bytes:
  `{"upload": {"Drop an .xlsx file here": {"name": "users.xlsx", "from": "generated:xlsx-users"}}}`.
- The step carries NO bytes and no path of the repository: the driver GENERATES the bytes of the kind
  (web/tests/e2e/uat-browser/uploads.ts). A step that carries bytes, a kind the driver does not know and a name of
  another type than the kind are refused by the validator (web/tests/e2e/uat-browser/format.ts) before the run starts.
- The kinds and what they are:
  - `xlsx-users`: a minimal workbook (a ZIP with the five parts of an xlsx) whose first sheet holds the three columns
    the import takes (`username`, `display_name`, `email`, `Letflow.Identity.UserImport`) and two invented users. The
    run id is in their names, so a second run creates its own users and not the users of the run before it; their
    addresses are of the reserved `example.invalid` domain, so no mail of the run can reach a person.
  - `png-logo`: a 32x32 PNG built from its bytes (the logo write path checks the signature,
    `Letflow.Identity.TenantLogo`).
  - `json-bundle`: the shape of the exported company configuration (`Letflow.TenantConfigBundle`): the schema version,
    the tenant settings and the module settings, both of them empty, so an import of it changes nothing.
- The name of the file must end with the extension of the kind (`.xlsx`, `.png`, `.json`): a drop zone refuses a file of
  another type (web/src/components/ui/DropZone.tsx), and the logo takes the type of the file as well (`image/png`).
- THE CONTROL IS FOUND BY WHAT THE USER SEES, and the input is BEHIND it: a drop zone holds an `input[type=file]` that
  is `sr-only` and `aria-hidden` (web/src/components/ui/DropZone.tsx), so the robot takes the text the user reads (the
  title of the drop zone) and the input behind that text. A control with no visible text of its own is named by its test
  id (`dropzone-input`), as the other verbs allow.
- The text of the control is checked against the message catalogue (rule 4 of section 3); a test id is not a text of the
  screen, so a key without a space is not checked against it.
- The failure line names the control and the file:
  `step U1 | verb upload | expected a file input for "Drop an .xlsx file here" | saw the screen holds no file input`.
- The reader is the driver (web/tests/e2e/uat-browser/driver.ts, the case `upload` and the function `fileInputOf/3`); the
  bytes are built by web/tests/e2e/uat-browser/uploads.ts; the tests are web/tests/unit/uatBrowserUpload.test.ts.
- The direction of a sort is a separate thing and is read from the screen itself: the button of a sorted column carries
  the direction in its name (`Created: ascending`), so a scenario clicks that name to turn the order and to prove that
  the screen is in that direction.

## 6. Files and how the leg gets them

- Folder: test/uat/browser/ (new; test/uat/processes/ is untouched). Name: `<BP-ID>-<name>.json`, one process row
  per file, the same `bp_entry` rule as the API files.
- DONE (T-4279): the leg takes a scenario file or a blank-separated list of them (`UAT_BROWSER_SCENARIO_FILE`,
  uat_browser.sh (the variable in the header) and 202-207 (the code that reads it)), runs the generic driver
  spec on each one (one run per file, its own log directory, its own
  verdict line `<scenario>/<file stem>`, its own p1 task on a red), and keeps the per-step pictures in the run
  directory. Without that variable the leg takes ONE named Playwright spec (`UAT_BROWSER_SPEC`, uat_browser.sh),
  as before. It stays QA only and never retries.

## 7. The column `browser_scenario`

Every owner-facing form or screen row of the BP docs gets the field `browser_scenario` in docs/bp/<area>.json:
`"no"` or `"yes: test/uat/browser/<file>.json"`. In this change it is filled for the platform area:
BP-PLATFORM-48 and BP-PLATFORM-01 = `yes: test/uat/browser/BP-PLATFORM-01-register-tenant-ui.json`; every other row of every other
area is `no` BY DEFAULT and is listed by the generator of the list (build task 5). What the catalog check must learn
(build task 5): a row with a screen form must carry the field; a `yes` must name a file that exists (the same rule as
`scenario`); the generated page gets a column `browser scenario`.

## 8. Build tasks for the operator to queue (in order)

1. DONE (T-4348): `uat browser: the generic driver spec (reads a browser scenario file, plays the verbs, label-first,
   waits for visible text, screenshot per step, masked secrets, the one-line failure line) and the guard that a
   scenario file obeys this page (verbs known, no sleeps, labels exist in the catalogue)`.
2. DONE (T-4279): `uat_browser.sh: take a scenario file or a list (UAT_BROWSER_SCENARIO_FILE), one verdict line per
   file, pictures kept in the run directory, QA only, no retry`.
3. DONE (T-4349): `browser scenario 1: tenant registration (section 5) with its cleanup`.
4. `browser scenario 2: the maintenance request (BP-MAINTENANCE-01 and -09: report a fault, see it in the list)`.
5. `browser scenario 3: the approval route (BP-PLATFORM-39: start, the approver sees the task, approves)`.
6. `catalog: the browser_scenario field (check_catalog.py and bp_doc.py learn it; default no; generated list)`.
7. `form owner: Tenant type and Invitation language as real drop-downs in the generic task form` (finding, section 2).

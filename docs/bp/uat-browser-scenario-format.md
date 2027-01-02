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
(section 2 and section 5e). T-4987 (22 Dec 2026) added section 4c (the harness prefix and the realm line),
written at origin/main 92ce6e015; the pointers of the older sections were not re-read in that round and stand
as they were read at 0e2bf7b44:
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
  web/tests/e2e/uat-browser/driver.ts (`playVerb/7`, the driver that plays them);
- the harness errors and the realm line of section 4c: web/tests/e2e/uat-browser/format.ts (`HARNESS_PREFIX`,
  `HarnessError`, `subst`) and web/tests/e2e/uat-browser/driver.ts (`buildVars`, `loadScenario`, `realmNote`,
  `realmInUrl`), with their offline tests in web/tests/unit/uatBrowserDriverHarness.test.ts.

T-4994 added section 6b (the hand-over of a block: the `outputs` of a scenario) and section 9.5 (the
company and the personas of a block), read at origin/main (bca64d814), 22 Dec 2026, and re-read in the
merged tree of origin/main (165bf50c5), 22 Dec 2026 (the trunk moved the harness errors and the realm line
of T-4987 and the `upload` verb of T-4937 into the driver and the format; the names below are in that
tree). The driver that
writes the hand-over is `web/tests/e2e/uat-browser/driver.ts` (`writeOutputs/3`), the field of the format
is `Scenario.outputs` of `web/tests/e2e/uat-browser/format.ts`, and the guard of the folder is
`web/tests/unit/uatBrowserFormat.test.ts` (with the offline tests of the hand-over in
`web/tests/unit/uatBrowserOutputs.test.ts`).
T-4995 (22 Dec 2026) rewrote the table of the personas of section 6b and the paragraph that named
the files of the block that made their own company, and wrote the rules of a CONVERTED member file
(no company of its own, the inputs of the setup file, the run id in every name, the sign-in through
the identity provider and the file that names no catalogue); the change was read in the merged tree
of origin/main (`8b80fb5c5`), 22 Dec 2026.
T-4996 (22 Dec 2026) converted the second six files of the block (BP-HR-22, BP-HR-24, BP-HR-31,
BP-HR-32, BP-HR-33, BP-HR-34) and wrote the three rules they needed: the date of the run (the year
of a year series and the contract of a hiring), the record a file hires for itself (the hiring order
writes the assignment row and the end date of the probation) and the refusal of a shared company
(the user without the HR grant is the director, not the administrator); read at origin/main
(`32969bd4b`), 22 Dec 2026.
T-4997 (22 Dec 2026) converted the last seven files of the block (BP-HR-35, BP-HR-41, BP-HR-52,
BP-HR-71, BP-HR-72, BP-HR-92, BP-HR-93) and wrote the four rules they needed: the grant of the role
of the HR officer (a file does not take the grant of the setup file back in a shared company), the
user without the HR grant (the director), the year of the company's own calendar (the take-over is
skipped when the year is open already) and the date on the Russian screen (the day first, the day
and the month of the file itself); it also named the three HR walk files that are in no line of
the block of the night; read at origin/main (`b6f0270cc`), 22 Dec 2026 (the claims of the paragraph
-- the error codes of the calendar, the pack of the country, the write of the organisation and the
list of the night of the TEAM repository -- were re-read at that revision; the branch carries the
trunk commit `d7f7bb226` on top of it, which touches no file this page cites). The claims of the
paragraph and of the table of section 6b were re-read AGAIN at origin/main (`239d3d40a`), 23 Dec
2026, in the merged tree the branch carries (the trunk moved on: a dependency patch, the MES routes
and two map rows -- no file this page cites); the two statements that were wrong at the older
revision were corrected in that tree: the count of the member files that write the organisation
(sixteen, not five) and the list of the `BP-PLATFORM-` walks that name the fixed company (eight,
BP-PLATFORM-64 was missing).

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
| `expect_value_shape` | `{"expect_value_shape": {"id": "tenant-first-admin-password", "pattern": "^\\S{8,}$"}}` | a value of the right shape is shown in the element with that test id: the robot reads the value (again and again until it has the shape or the bound of the step ends, T-5800), checks the shape and forgets it — the value itself never reaches a line, a note or a picture (T-4485) |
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
value), `previous_month_year` and `previous_month` (the month before the day of the run, for example `2026` and `11`), `run_year`
(the year of the day of the run): an
API step of a screen that opens the month before today names that month in its path without a calendar date in the file.

Note on `skip_if` (T-4994): a step may run ONLY when the state of the run says so:
`{"skip_if": {"var": "company_status", "not_equals": "active"}}` -- the step is SKIPPED when the variable does NOT hold
that text (and when the run has no value of it at all); `{"skip_if": {"var": "name", "equals": "x"}}` is the opposite
form: the step is skipped when the variable holds that text. A skipped step is NOT a failure: the run goes on. The form
is the browser leg's own: the API runner's `skip_if` (a list of the names of the variables that are already there) has
no use here, because every input of a browser scenario is in the variables of the run from the start. The reader of the
field is the driver (`web/tests/e2e/uat-browser/driver.ts`, the case `skip_if` of `playStep/2`).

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

## 4c. The harness errors and the realm of the run (T-4987)

Two lines of the output of a run are NOT about the product:

- **THE HARNESS PREFIX.** An error the HARNESS raises -- the scenario file cannot be read, the file breaks
  the format (an unknown verb, a missing cleanup), the run was not given an input, a variable the file names has
  no value, the login of the identity provider failed before the first step -- is thrown with the prefix
  `HARNESS: ` in front of its text. The text itself never changes, so every grep on the old words holds:
  `HARNESS: input hr_officer_username has no value (UAT_BROWSER_INPUT_HR_OFFICER_USERNAME)`. A failure a STEP
  raises (a selector not found, an expectation that did not hold, an answer that is not the status the step
  expects) is NOT prefixed: it is a red of the product and its line is the line of section 4. The reader of a
  run (the nightly's classifier) tells the two apart and opens no product defect for a harness error.
- **THE REALM LINE.** Once the run knows the realm of its company, the driver prints ONE line
  `uat realm: <name>` into the output of the run. The name is the realm of the tenant: `t-` and 20 hex digits
  for a company the platform provisioned. The driver knows it in two ways: the scenario SAVES it
  (`save: {"realm": "$.idp_realm_id"}` of the tenant record -- the throw-away company the run registered,
  section 5), or the login of a FIXED company shows it in the address of the identity provider
  (`<idp>/realms/<name>/...`). The nightly's "realm recorded" check (project/scripts/nightly_realm_run.sh of
  the TEAM repository) reads the run's own files and looks for that name; a leg whose files name no realm is
  UNRECORDED, and nobody learns which realm the run left on QA.

## 4d. The limit of the environment: a step that cannot be performed here (T-5252)

A step may declare the RECORDED LIMIT of the environment it runs in: the answer that means "this walk
cannot be performed HERE" (the setting of the environment is off, so the route refuses with the code the
limit names). The product answered CORRECTLY, so that answer is a fault of the ENVIRONMENT and not a red
of the product, and the walk stops with a HARNESS fault (section 4c): the leg of the night opens no p1
task for the file (T-4986: a fault of the environment never opens a task per file -- the night opens one
for the class).

```json
{ "id": "U14", "actor": "tenant_admin",
  "do": { "api": "POST", "path": "/api/v1/identity/users/${user_id}/sign-in" },
  "expect": { "status": 201 },
  "limit": { "status": 409, "code": "sign_in_creation_off",
             "because": "this deployment has the setting LETFLOW_REALM_USERS_ENABLED off (the setting is a property of the deployment: QA has it on since 30 Dec 2026, the pilot's own deployment and production keep it off)" } }
```

- `status` is the status the refusal carries, `code` the code of the answer (the `detail` of the problem
  body) when the route names one, `because` the reason in ONE line, with the record it rests on. A limit
  WITHOUT a code accepts EVERY answer of that status, so a route that names a code in its answer must have
  that code in the limit: the limit hides ONE answer, never a whole status. A limit without a reason is no
  limit: the reader of a run must know WHY the walk stopped. The limit belongs to a step with a `do` (it is
  the answer of a route), and the format refuses a limit without the status, with a code that is not a text
  or without a reason.
- The limit is read ONLY where the answer does NOT hold what the step expects. A file that wants the
  refusal as its own outcome (it expects the status) is never stopped by a limit, and an answer with
  another code or another status stays a red of the product: the limit hides nothing but the one answer
  it names.
- The walk stops at that step: the values the step would have saved are not there, so the steps after it
  cannot run. The file says so in its `description` and in the `says` of the step, so a reader knows
  before the walk starts that the environment has to carry the setting.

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
- A `do` step of an actor sends the token the actor's tab used on the actor's OWN address (`web/tests/e2e/uat-browser/driver.ts::realOpener`);
  a token the same tab uses on another address is never taken. A `blank` actor whose tab is already open is never reloaded to
  find a token: the step waits for the sign-in of the `ui` steps to make its first call (T-5513).

### 5c. An API step that must HOLD something (T-4507, scenario BP-PLATFORM-01-first-admin-ui.json)

- `expect.status` says which status the answer must carry. `expect.json` says what the answer must HOLD: a map of a
  path of the answer to the value at it. A path names a list item by its KEY, never by its position
  (`$.installed_modules[?module_id=org].module_id`), so a list that grows cannot move a read.
- **`expect.json` holds LITERAL values only (T-5089, 23 Dec 2026).** The driver reads it raw
  (`const wants = step.expect?.json`) and never substitutes a variable in it, so a map that holds `${var}` compares the
  answer with the TEXT `${var}` and can never hold. A step that wants a value of the run (the id of a person the
  administrator made) SAVES it and asserts what the answer holds literally:
  `{"do": {"api": "GET", "path": "/api/v1/me"}, "expect": {"status": 200}, "save": {"admin_user_id": "$.user_id"}}`
  (the corpus reads the id of the caller this way: BP-STOCK-01-receive-goods-ui.json step S1). The same rule holds for
  the PATH of the map: a path that holds a variable names nothing, because the reader of the path is the reader of the
  raw map too. The check of the change lane refuses a variable in an `expect.json`
  (`project/scripts/browser_walk_check.py` of the TEAM repository, not of the product; the rule of `engine/browser_walk.py`).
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

Four screens of the tenant administration take a file: the import of the users (a workbook), the logo of the company
(an image), the bundle of the configuration (a JSON file) and the official forms (a company's own .docx template). The
verb `upload` attaches a file to them.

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
  - `docx-two-column`: a company's own official form template, one Word table with `name.kk`
    left and `name.ru` right, made-up text and one unknown name.
  - `json-bundle`: the shape of the exported company configuration (`Letflow.TenantConfigBundle`): the schema version,
    the tenant settings and the module settings, both of them empty, so an import of it changes nothing.
- The name of the file must end with the extension of the kind (`.xlsx`, `.png`, `.json`, `.docx`): a drop zone refuses a file of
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

### 5f. The `Idempotency-Key` header of a write step (T-5542)

Some write routes read their idempotency key from the HEADER and refuse the write without it. The recipe routes of the
MES module do: `lib/letflow/modules/mes_core/router.ex::idempotency_key/1` answers 400 `idempotency_key_required` when
the header is missing, empty or longer than 200 bytes. A step of such a route names the key ON THE STEP, and the driver
sends it as the header:

```json
{ "do": { "api": "POST", "path": "/api/v1/modules/mes_core/recipes", "body": { "product_item_id": "${product_id}", "code": "UAT-M11-R-${run_id}", "name": "UAT rye loaf recipe ${run_id}" }, "idempotency_key": "uat-mes11-${run_id}-recipe" } }
```

- The key of a step is a TEXT, not empty and at most 200 bytes; the validator refuses it otherwise
  (web/tests/e2e/uat-browser/format.ts), before the run starts.
- The key of a step is NOT a body key: the allow-list of the route names only its own fields, so a body that carries
  the key beside them is refused with 422 `field_not_allowed`. A route that POPS the key off the body (the module
  routers that use `lib/letflow/modules/router_kit.ex::pop_key/1`) takes it from the BODY instead: there the key stays
  in the body, the way the walks of section 9.3 write it. The rule is the route's own: read the route before the walk
  names the key.
- The same key under the same request is the RETRY of a write (the answer is the stored result of the first call, no
  second row and no second audit entry), and under a different request it is refused with 409 `idempotency_key_reuse`.
  A walk that wants both names the same key twice on purpose.
- The reader is the driver (web/tests/e2e/uat-browser/driver.ts::apiStep); the tests are
  web/tests/unit/uatBrowserIdempotencyKey.test.ts.

## 6. Files and how the leg gets them

- Folder: test/uat/browser/ (new; test/uat/processes/ is untouched). TWO kinds of file live there:
  - the WALK of a process row: name `<BP-ID>-<name>.json`, one process row per file, the same `bp_entry`
    rule as the API files;
  - the SEED of a row (section 9): name `seed-<name>-ui.json`, no `bp_entry` (a seed is a RECIPE, not the
    walk of a row: the row's own `browser_scenario` must keep naming the walk of THAT row). The guard of
    the folder (web/tests/unit/uatBrowserFormat.test.ts) knows both names; a file of the second kind obeys
    every other rule of this page.
- DONE (T-4279): the leg takes a scenario file or a blank-separated list of them (`UAT_BROWSER_SCENARIO_FILE`,
  uat_browser.sh (the variable in the header) and 202-207 (the code that reads it)), runs the generic driver
  spec on each one (one run per file, its own log directory, its own
  verdict line `<scenario>/<file stem>`, its own p1 task on a red), and keeps the per-step pictures in the run
  directory. Without that variable the leg takes ONE named Playwright spec (`UAT_BROWSER_SPEC`, uat_browser.sh),
  as before. It stays QA only and never retries.

## 6b. The hand-over between the files of a block (T-4994)

A BLOCK of files (the HR block of the night: nineteen browser files that share ONE company) is one setup
file, the files of the block and one teardown file. The setup file registers the company and the personas
and hands their names and their passwords over to the files of the block; the teardown file purges the
company at the end of the night.

- A scenario declares `outputs`: a list of the names of the values of the run. The driver writes them at
  the END of the run -- also when a later step failed, for the names that were saved before it -- to the
  file the environment names (`UAT_BROWSER_OUTPUTS_FILE`), one `NAME=value` line per name, mode 600 (the
  file holds the passwords of the personas). NOTHING of them is printed: the file is the only place the
  values reach.
- Without the variable there is no file at all, and a scenario that declares no `outputs` writes none
  either: the hand-over of a block is never overwritten by the member files that follow it.
- The names are the names of the variables of the run: the inputs (with their defaults), the values the
  `save` of a step kept and the values of the inputs the harness passes. A name that the run has no value
  for is left out of the file.
- The guard of the folder (web/tests/unit/uatBrowserFormat.test.ts) knows the field: a list of names, no
  empty one. The reader of the file is the harness of the block, which passes every line to the next run
  as `UAT_BROWSER_INPUT_<NAME>`.

The two files of the HR block are `test/uat/browser/BP-HR-00-block-setup-ui.json` (the company and the
three personas: the tenant administrator, the HR officer and the director) and
`test/uat/browser/BP-HR-99-block-teardown-ui.json` (the purge of the company). Their personas and the
roles of docs/roles.md they hold:

| persona | role | the grant of the company | the files of the block that name it in their inputs today |
|---|---|---|---|
| `tenant_admin` | TENANT_ADMIN (the first administrator of the company) | `HrAccess` on the role TENANT_ADMIN (BP-HR-02 grants it through the card of the roles) | seventeen of the nineteen member files: every one except BP-HR-92 and BP-HR-93 (they need the calendar only). Sixteen of the nineteen let the administrator write the organisation of the run (the legal company; the site, the unit and the position as well -- except BP-HR-04, which writes the legal company alone, and BP-HR-31, which writes no position), because the write of the organisation is an ordinary permission a tenant may not grant (`OrgStructureWrite` and `OrgEmployeesWrite`, which no grant of the block gives to anybody but TENANT_ADMIN); the two calendar files write none |
| `hr_officer` | TASK_WORKER | `HrAccess` on the role TASK_WORKER | the fifteen member files that name him: every one of the nineteen except the four that run as the administrator alone (BP-HR-02, BP-HR-03-hr-employee-card, BP-HR-03-hr-employee-create, BP-HR-04) |
| `director` | TENANT_AUDITOR | `HrOrdersSignRead` on the role TENANT_AUDITOR | BP-HR-34, BP-HR-71 and BP-HR-72 (the orders that wait for a signature, and the refusal of a file) |

T-4995 (part 1 of 3, 22 Dec 2026) converted the first six files of the block to the inputs of the
setup file: BP-HR-02, BP-HR-03-hr-employee-card, BP-HR-03-hr-employee-create, BP-HR-04,
BP-HR-21-orders-ui and BP-HR-21-new-order-menu-ui. A file of the block now (a) registers NO
company of its own and purges NO company (the teardown file purges the one company of the block),
(b) names in its `inputs` exactly the outputs of the setup file it uses and carries NO `defaults`
for them (no fixed company, no password), (c) invents the data it needs itself, with the run id in
every name, so that the records of two files of the block cannot collide in the shared company,
and (d) signs its personas in on the company's OWN address with the credentials of the setup file:
the actor is `login: "blank"` with the company's address as its `base`, and the sign-in steps of
the identity provider are the steps of the file (the same shape as the setup file). A file that
signs a persona in names NO `catalogue`: the labels of the identity provider are its own, so the
labels of such a file come from two catalogues and rule 4 of this page checks one file.

The files of part 2 (BP-HR-22, BP-HR-24, BP-HR-31, BP-HR-32, BP-HR-33 and BP-HR-34) were
converted by T-4996 (22 Dec 2026) the same way. Three rules came with them:

- THE DATE OF THE RUN. A file no longer takes a date as an input of the operator, so it writes the
  date of the run itself: a year variable of the run and a day and a month fixed by the file (`01-01`).
  The month of `previous_month` is NOT a safe part of a date: it is not padded (`2` for February), and
  `Date.from_iso8601("2026-2-01")` is refused, so a file writes the month itself. The К series counts
  PER YEAR, so the date of an order of that series has to be in the year of the approval (or in
  December of the year before it, and then only in January, the rule of the year of T-5689): the file
  writes `${run_year}-01-01` (`run_year` is the year of the day of the run, so it is right in January
  too, T-5570). `previous_month_year` (the year of the month before the day of the run) stays for a date
  that is not the date of a numbered document. The Л/С series has no period, so the date of a hiring
  order is free.
- THE RECORD A FILE HIRES FOR ITSELF. Two rows of the product are written by the approval of a
  hiring order and by nothing else: the row of the assignment register and the end date of the
  probation of the card. A file that needs one of them builds its own hire through the product's own
  routes: the hiring (`POST /hirings`), its application step (`POST /hirings/{id}/steps/application/
  complete` with the id of the candidate card), its contract step (`POST /hirings/{id}/steps/contract/
  complete`, and the body IS the contract), the approval of the contract (`POST /contracts/{id}/
  approve`) and the hiring order (`POST /orders` with the kind `hiring`, whose body names the
  contract and nothing else) with its approval (`POST /orders/{id}/approve`). The id of the contract
  is read from the hiring (`$.contract_id`), because the hiring is the only place the web can learn
  it.
- THE REFUSAL OF A SHARED COMPANY. The company of the block is shared, so the grants of the earlier
  files of the block are still there: BP-HR-02, BP-HR-03 and BP-HR-04 give the HR permission to the
  role TENANT_ADMIN, so the administrator of the company is NOT the user without the HR grant any
  more. The user without the HR grant is the DIRECTOR of the block (the role TENANT_AUDITOR, which
  carries only the permission of the orders that wait for a signature).

The files of part 3 (BP-HR-35, BP-HR-41, BP-HR-52, BP-HR-71, BP-HR-72, BP-HR-92 and BP-HR-93)
were converted by T-4997 (22 Dec 2026) the same way. Four rules came with them:

- THE GRANT OF THE ROLE OF THE HR OFFICER. The role of the HR officer of the block is the role
  the setup file bound to its group (TASK_WORKER), and the setup file granted the HR permission
  to it. A file that grants the HR permission itself (BP-HR-71) names that role in the body of
  the PUT, and it does NOT take the grant back in its cleanup: the company of the block is
  shared, and the files of the block that run after it need the HR permission of that role. The
  cleanup writes the grant of the setup file once more.
- THE USER WITHOUT THE HR GRANT IS THE DIRECTOR. The rule of part 2 holds for the whole rest of
  the block: the administrator of the company holds the HR permission already (the earlier files
  of the block granted it to the role TENANT_ADMIN), so the refusal of a file is the DIRECTOR
  (the role TENANT_AUDITOR, which carries only the permission of the orders that wait for a
  signature). BP-HR-71 refused the documents of the employee with the administrator and now
  refuses them with the director.
- THE YEAR OF THE COMPANY'S OWN CALENDAR. A day can only be written into a year the company has
  opened (the server refuses it with `calendar_year_not_taken`), and the second take-over of a
  year is refused with `calendar_year_taken`. A file of the block that writes days of the
  calendar (BP-HR-92, BP-HR-93) therefore reads the calendar of the year first (the answer says
  whose calendar it is, `source`), and takes the year over only when the year is not the
  company's own yet: the step carries `skip_if: {"var": "calendar_source", "equals": "company"}`
  and a skipped step is not a failure. The dates of two files of the block must differ (a date
  that is already there is refused with `calendar_day_exists`), and the days of the country are
  in the company after the take-over, so a file picks a day the country's calendar does not hold.
- THE DATE ON THE RUSSIAN SCREEN. The working calendar writes a date as the day first
  (ДД-ММ-ГГГГ) and the field of the screen converts a pasted year-first text into that form
  (the mask of the date field), so a file types the day and the month itself and takes the year
  of the run (`previous_month_year`). The leave form of BP-HR-52 is a date field too, so its two
  days are written the same way; the span is five working days of February, a month without a day
  of the country's calendar (the count of the leave asks the country for the year, and the pack of
  the country holds the year 2026 only).

Three files of the `BP-HR-` walks are NOT in the block of the night and still name the fixed company
`sss-co` of their own: BP-HR-23-order-register-ui, BP-HR-25-bonus-order-ui and
BP-HR-82-transfer-print-ui. The list of the night is
`project/scripts/nightly-browser-specs.txt` of the TEAM repository (the block `hr`, nineteen
member files); the three files above are in no line of it. (Other files of the HR walks carry the
`BP-PLATFORM-` prefix and name the same fixed company -- BP-PLATFORM-55, BP-PLATFORM-57,
BP-PLATFORM-60, BP-PLATFORM-61, BP-PLATFORM-62, BP-PLATFORM-63, BP-PLATFORM-64 and
BP-PLATFORM-65; they are walks of the platform area, not members of the HR block, and no line of
the list of the night names any of them.)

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

## 9. The seeds a scenario creates for itself (T-4936)

Owner rule (memory `UAT admin-driven`, 22 Dec 2026): only the OPERATOR credential of the leg is fixed. Every
other person and every other datum a scenario needs is created through the product's OWN admin flows, in the
throw-away company the scenario registers itself (the `uat-tmp-<run>` company of section 5), and is gone when
the company is purged. There is no seeded persona list for the browser leg and no special list of accounts:
a scenario that needs a second person, a stock item with a balance or a shared access value BUILDS it.

The three blocks below are the reusable recipes. Each one names the route (and the screen that calls it) and
the label the user sees. Each one has an example file next to it in `test/uat/browser/`:

| seed | recipe | example file |
|---|---|---|
| a persona (a user with a role) | 9.1 | `seed-technician-task-worker-ui.json` |
| a second approver (a person who may decide) | 9.2 | `seed-second-approver-ui.json` |
| a stock item WITH A BALANCE | 9.3 | `seed-stock-balance-ui.json` |
| a shared access value (active and revoked) | 9.4 | CANNOT be built today (see the block) |
| the company and the personas of a BLOCK | 9.5 | `BP-HR-00-block-setup-ui.json` (and `BP-HR-99-block-teardown-ui.json`) |

### 9.5 The company and the personas of a BLOCK (T-4994)

The recipes above make a company for ONE scenario. A BLOCK of files (the HR block of the night: nineteen
files) shares ONE company, because a realm per file is too many (the reaper keeps a realm about three
nights, the cap of the night is 45). The block therefore has two more files of its own:

- `test/uat/browser/BP-HR-00-block-setup-ui.json`: the company (recipe 9.0) and the personas of the block
  (recipe 9.1), with the roles of docs/roles.md and the grants of the tenant's own card
  (`PUT /api/v1/tenant/role-grants`, section 6b). The HR module is installed through the module
  lifecycle screen first: a fresh company carries only the four default modules, and the HR permissions
  of the grant card appear only with the `hr` module.
- `test/uat/browser/BP-HR-99-block-teardown-ui.json`: the deactivate and the purge of that company (the
  platform's own calls; a purge that answers other than 200 FAILS). Both answer 200 for a company that
  is already gone (the product keeps the row of a purged company, REQ-580), so the teardown can run
  twice. The sign-in of the administrator (the proof that the run removes the company of the block) is
  SKIPPED when the company is not active any more: a company that is already gone has no realm to sign
  in to, and a skipped step is not a failure (section 2, the note on `skip_if`).
  The cleanup deactivates and then purges as well (T-5051): the cleanup runs after a red step too, and the
  purge of a company that is still active is refused, so a sign-in that fails must not leave it behind.

The setup file hands the names and the passwords of the personas over to the files of the block through
the `outputs` of the run (section 6b). The setup file does NOT purge the company: the teardown file of
the block does, after the files of the block have used it.

Read at origin/main `ab73ea4ef` (21 Dec 2026): every route, permission and field below was read in that tree
(the route tables of `lib/letflow/routers/identity.ex`, `lib/letflow/modules/stock/router.ex`,
`lib/letflow/modules/org/router.ex`, `lib/letflow/modules/locations/router.ex`,
`lib/letflow/routers/entities.ex`, the role model of `lib/letflow/identity/role_registry.ex`, the grant list
of `lib/letflow/api/authorization.ex` and the permission goldens of `priv/permission_matrix/`).

### 9.0 The company and the first administrator (every seed starts here)

1. The platform administrator (`admin`, the saved state of the leg) registers the throw-away company through
   the platform's own form: menu `Register tenant`, the fields `Slug`, `Name`, `Hostname`,
   `Administrator e-mail`, `Tenant type` (`test`), `Invitation language` (`en`), the button `Complete`, the
   text `Task completed` (section 5). The company's own address is `https://${slug}.${hostname_suffix}`.
2. The company's first administrator: the invitation mail of the QA Mailpit carries the one-time password
   (a `mail` step, `^Temporary password: (.+)$`); the administrator signs in on the company's own address (the
   identity provider's `Username or email`, `Password`, `Sign In`) and is made to set a new one
   (`Update password`, `New Password`, `Confirm password`, `Submit`). The administrator is the actor
   `tenant_admin` of the recipe files: `{"login": "blank", "base": "https://${slug}.${hostname_suffix}"}`.
3. Every recipe below runs as that administrator (its API steps use its session). The recipe files end with
   the purge of the company (section 5): the cleanup ALWAYS runs, so a red run leaves nothing behind either.

### 9.1 A persona: a user that holds a role

The product's own flow for "a person of the company" is the user route of the identity router (the screen
behind it is `Users` → `+ New User`, the fields `Username`, `Display name`, `Email`). A user holds a role
through a GROUP the role is bound to. A new company ALREADY has every built-in role (except
`PLATFORM_ADMIN`) bound to a group of the same name
(`Letflow.Identity.RoleRegistry.seed_default_platform_role_groups/1`), so the persona JOINS that group; the
flow is three writes and one read:

| # | route | body | answer |
|---|---|---|---|
| 1 | `POST /api/v1/identity/users` | `username`, `display_name`, `email` (and `status`) | 201, `id` |
| 2 | `GET /api/v1/identity/roles` | -- | 200; save `$.items[?name=TASK_WORKER].group_id` |
| 3 | `POST /api/v1/identity/groups/{that group id}/members` | `user_id` | 201 |
| 4 | `POST /api/v1/identity/users/{user id}/sign-in` | `{}` (the route refuses a body) | 201 `{"user": ..., "temporary_password": ...}` while `LETFLOW_REALM_USERS_ENABLED` is on (it is ON on QA since 30 Dec 2026); 409 `sign_in_creation_off` while it is OFF (the pilot and production) |

Do NOT make a new group and bind the role to it with `POST /api/v1/identity/roles`: a role name is bound to
ONE group, so that answers 409 `role_already_bound` (section 9.2).

**THE SETTING OF STEP 4 (named, not hidden, 23 Dec 2026; ON on QA since 30 Dec 2026).** The login of a user the administrator made is
created by `POST /users/{id}/sign-in`, and that route answers 409 `sign_in_creation_off` while the setting
`LETFLOW_REALM_USERS_ENABLED` is off. The owner turned the setting ON for QA on 30 Dec 2026, after infra built
the provisioner call (`docs/migration/decisions/0072-tenant-provisioner-realm-per-tenant-on-qa.md` section 8b); it stays
OFF on the pilot's own deployment and in production (`docs/runbooks/pilot-first-month.md`, section "The created-user sign-in flag
(option b): ON on QA, OFF on the pilot's own deployment"). On QA the route answers 201 with the one-time password once, so a
walk that builds a persona CAN sign that persona in. The realm of the company matters: only a realm the
PROVISIONER made qualifies (the tenant's `idp_realm_id` must equal `Letflow.Signup.RealmProvisioner.label/1` of
its tenant id), so the company of a walk is registered through the platform's own form (recipe 9.0), which is
what makes its realm a provisioner's realm; a company whose realm was made by hand answers 409 `realm_not_provisioned`
instead. The realm template of a company forbids self-registration (`priv/keycloak/provisioner/v3/tenant-realm.json`:
`registrationAllowed` false), so the only login a company has is the one of its first administrator -- until
the sign-in route creates one.

**WHAT A FILE THAT NEEDS THE LOGIN OF A PERSONA DOES.** The walk needs the login, so the file expects `201`
at step 4 and SAVES the one-time password (`save: {"persona_first_password": "$.temporary_password"}`),
because the step after it signs the persona in with that password. On QA the setting is on, so the route
answers 201 and the walk carries on; the file declares NO limit on that step. The limit of section 4d is for
an environment that cannot answer the step at all (a setting that is off there, a module that is not
installed); a file that names a limit the environment does not have any more only hides a red of the product.
A file that needs no password afterwards (a walk whose purpose IS the refusal) may expect `409` and save
nothing.

A file that does this says so in its `description` and in the `says` of the step, so a reader knows that
the walk needs the setting ON in the environment it runs in. The five files of the corpus that build a persona this way:
BP-HR-00-block-setup-ui.json (the HR officer and the director), BP-STOCK-09-10-count-order-ui.json (the
chair of the commission), BP-TENANT-ADMIN-49-custom-role-hr-clerk-ui.json (the yardman and the
colleague), seed-second-approver-ui.json (the second approver) and
seed-technician-task-worker-ui.json (the technician).

- A user holds a role through the members of the group the `:platform_role` row names
  (`Letflow.Identity.roles_by_user/2`); the role's permissions are the role's own
  (`Letflow.Api.Authorization.core_role_allows?/2`).
- Adding a member to the group of a built-in role needs the permission the tenant administrator holds
  (`priv/permission_matrix/core.golden`).
- The create route takes NO password and NO role: `Letflow.Api.Validation.validate/2` keeps only the fields
  of the schema (`lib/letflow/api/validation.ex::validate/2`), so a `password` or a `role_ids` in the body is dropped
  (the web form sends both: a finding for the product, not for this page).
- The login of the persona comes from the sign-in route: the one-time password is returned ONCE, is never
  stored and never logged (`cache-control: no-store`). The scenario saves it in a variable whose name says
  password (the run masks it in every line, every note and every picture) and the persona signs in on the
  company's own address with it; the identity provider then asks for a new password. The route answers
  409 `sign_in_creation_off` while the setting `LETFLOW_REALM_USERS_ENABLED` is off (the setting of step 4
  above); on QA the setting is on, so the file expects 201, saves the one-time password and says in its
  `description` that it needs the setting ON in the environment it runs in.
- The proof that the role works is a call the role may make and a user without it may not: a `TASK_WORKER`
  reads `GET /api/v1/tasks/inbox` (the inbox of the technician, the screen of BP-MAINTENANCE-11).

### 9.2 A second approver: a person who may decide

`ProcurementRequestDecide` (BP-PROCUREMENT-16, -17) and `StockApprove` (BP-TENANT-ADMIN-21) are CORE
permissions: `priv/permission_matrix/modules/procurement.golden` gives them to `TENANT_ADMIN` and
`PLATFORM_ADMIN` only, and the tenant's own grant card (`PUT /api/v1/tenant-role-grants`, the card
`Roles and permissions` of the screen `Users and groups`) CANNOT give them to another role:
`Letflow.Api.Authorization.grantable/0` closes the list to the `restricted` permissions the installed modules
declare and to the two asset atoms of `STOREKEEPER`, and a tenant-defined role may carry only that list
(`grantable_custom/0`). So the second approver of a throw-away company IS a second tenant administrator,
and the recipe is:

| # | route | body | answer |
|---|---|---|---|
| 1 | `POST /api/v1/identity/users` | as 9.1 | 201, `id` |
| 2 | `GET /api/v1/identity/roles` | -- | 200 `{"items": [{"name": "TENANT_ADMIN", "group_id": ...}]}` |
| 3 | `POST /api/v1/identity/groups/{the administrator's group id}/members` | `user_id` | 201 |
| 4 | `POST /api/v1/identity/users/{user id}/sign-in` | `{}` | 201, the one-time password, while the setting is on (it is ON on QA); 409 `sign_in_creation_off` while it is off (the pilot and production) |

- A role NAME is bound to ONE group in a company: `POST /roles` answers 409 `role_already_bound` for a
  second group, so the second administrator JOINS the group the administrator's role already names (the
  scenario reads that group id in step 2 and saves `$.items[?name=TENANT_ADMIN].group_id`). Moving the
  binding is `POST /roles/{id}/rebind` and is NOT what a scenario wants.
- The administrator's group must not be emptied: the product refuses the removal of the last tenant-wide
  administrator (409 `last_tenant_wide_admin`).
- The proof that the persona is an administrator: it reads `GET /api/v1/identity/users` (only an
  administrator may read the list of the users) and `GET /api/v1/me` answers its own `user_id`.
- LIMIT (named, not hidden): the procurement module must be INSTALLED in the company before its routes
  answer (the module lifecycle screen, `Install modules`); the company of the recipe installs only the four
  default modules (org, locations, catalog_items, stock).

### 9.3 A stock item WITH A BALANCE on the from side

BP-ASSETS-07 needs a stock item that has stock at a place. A fresh company has no organisation at all (the
org module's install activates its types and seeds no company), and the receipt names an org unit, a place, a
responsible employee and the item, so the recipe builds the chain in the product's own order:

| # | route | body | answer |
|---|---|---|---|
| 1 | `GET /api/v1/me` | -- | 200, `user_id` |
| 2 | `POST /api/v1/modules/org/legal-entities` | `code`, `name`, `bin`, `idempotency_key` | 201, `record_id` |
| 3 | `POST /api/v1/modules/org/sites` | `code`, `name`, `legal_entity_id`, `idempotency_key` | 201, `record_id` |
| 4 | `POST /api/v1/modules/org/units` | `code`, `name`, `legal_entity_id`, `site_id`, `idempotency_key` | 201, `record_id` |
| 5 | `POST /api/v1/modules/locations/nodes` | `code`, `name`, `node_kind`, `idempotency_key` | 201, `record_id` |
| 6 | `POST /api/v1/modules/locations/links` | `org_unit_id`, `location_id`, `idempotency_key` | 201 |
| 7 | `POST /api/v1/modules/org/employees` | `code`, `full_name`, `org_unit_id`, `idempotency_key` | 201, `record_id` |
| 8 | `POST /api/v1/entities/records/catalog_uom` | `field_values` (`code`, `name`, `active`), `idempotency_key` | 201, `record_id` |
| 9 | `POST /api/v1/entities/records/catalog_item` | `field_values` (`code`, `name`, `base_uom_id`, `kind` (`material`), `active`), `idempotency_key` | 201, `record_id` |
| 10 | `POST /api/v1/modules/stock/documents` | `kind` (`receipt`), `org_unit_id`, `location_id`, `responsible_id`, `event_time`, `lines` (`catalog_item_id`, `catalog_uom_id`, `quantity`) | 201 the draft, `id` |
| 11 | `POST /api/v1/modules/stock/documents/{id}/issue` | `{}` | 200 |
| 12 | `POST /api/v1/modules/stock/documents/{id}/post` | `{}` | 200 (the posting instance) |
| 13 | `GET /api/v1/modules/stock/documents/{id}` | -- | 200, `state` = `posted` (polled) |
| 14 | `GET /api/v1/modules/stock/balances?sku={item id}&location={location id}` | -- | 200 the balance |

- A body of a write of a MODULE router carries the idempotency key the route pops off it
  (`lib/letflow/modules/router_kit.ex`: a body without the key is refused with `field_invalid`) and NO flag of its
  own: the write of the organisation, of the places and of the employees sets the flag itself, and a body that
  carries `active` is refused with `field_not_allowed` (`lib/letflow/modules/org/masters.ex`,
  `lib/letflow/modules/org/units.ex`, `lib/letflow/modules/org/people.ex`, `lib/letflow/modules/locations/tree.ex`).
- A body of a write of the RECORDS API carries its fields under `field_values` and the idempotency key beside them
  (`lib/letflow/routers/entities/record_writes.ex`: the schema of the write requires the object `field_values`, so a
  flat body is refused with `field_invalid`; the key is optional there).
- The org unit, the place, the employee and the item are RECORDS of the tenant: the entity types are written
  through the records API of the core (`POST /api/v1/entities/records/{entity type}`, the fields of
  `priv/modules/<module>/entity_definitions/<type>.json`), the organisation and the places through the write
  routes of their own modules. Their answer is the record map of the write
  (`Letflow.Routers.Entities.Support.record_map/2`): the id of the record is at `record_id`, its fields at
  `field_values`. The user route of 9.1 answers the user map instead, and its id is at `id`. The masters check of a receipt (`Letflow.Modules.Stock.Documents.Checks.masters/2`)
  refuses a place that is not linked to the org unit (`not_linked`) and a responsible that is not an active
  employee (`employee_not_active`).
- The unit of measure of the item is a record too (`catalog_uom`), and the item names it in `base_uom_id`.
- The `event_time` of the header is an ISO 8601 text with an offset. The browser leg has NO clock variable
  (its built-ins are `run_id`, `previous_month_year` and `previous_month`, section 2), so a scenario builds
  it from the month before the day of the run: `${previous_month_year}-${previous_month}-15T09:00:00Z`.
- The posting is a PROCESS: the balance is there a moment after the post, so the read of the document is
  polled (`every_s` 5, `for_s` 120) until its state is `posted`.
- A posted receipt is never deleted: it is reversed (`POST /api/v1/modules/stock/documents/{id}/reverse`).
  The purge of the throw-away company removes it and every other row of the run anyway.

### 9.4 CANNOT: a shared access value (active and revoked)

BP-STOCK-22 and BP-STOCK-24 need an active shared access value and a revoked one. The product HAS the admin
flow (`POST /api/v1/identity/shared-stock-access` creates or rotates the value and returns it once,
`DELETE /api/v1/identity/shared-stock-access` revokes it; `lib/letflow/routers/identity.ex::handle_shared_access_put/1` and `lib/letflow/routers/identity.ex::handle_shared_access_revoke/1`),
but the route is refused for a company that is not listed in the deployment setting
`LETFLOW_SHARED_STOCK_ACCESS_TENANTS` (`Letflow.SharedStockAccess.enabled?/1` reads
`config :letflow, :shared_stock_access_tenants`): the answer is 409 `shared_access_not_enabled`. The
throw-away company of a run is registered BY the run, so it is never in that list, and only the operator can
put a slug in it. That is a special list, so the seed is NOT built here; a scenario that needs it asks the
operator for a company of the list (and the value is then a bearer value, not a browser login: the six calls
of the shared access are `GET /qoimeks/:tenant_slug/...`, outside the SPA).

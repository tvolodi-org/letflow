# Item audit: L-08 and L-09 — what of the item outcome is not built

Audit date: 2027-01-02.
Product revision read: the product's `origin/main` = `2e12c7fe2` (the trunk this round read). The trunk moved four
times while the audit ran — to `d5af685ab`, to `8920e5234`, to `d4ec70f20` and to `2e12c7fe2`. `git diff --name-only
2b9ed01bd origin/main` names 66 files: the solution-pack override files, the requirement register, seven sibling
audit pages and one after-merge-review page under `docs/status/`, 37 files under `web/src/` (the instance screens
and their tests), 4 e2e specs and the files of `lib/letflow/definitions/` with their tests. None of the 32 paths
this page cites is in that diff, and every measurement below was taken again at `2e12c7fe2`.

Method: every part was checked in the CODE of that revision, read through `git show origin/main:<path>`. The item
titles, outcomes and dashboard statuses come from the team's own engine state (`state/team.db`, table `items`), not
from a document in this repository. No task was run for this audit, no code was changed and no status was changed.

Status vocabulary (the dashboard's): idea, designed, building, on_qa, accepted, in_production. `on_qa` is used only
when a user can really use the item on QA.

---

## Item L-08 — "Form validation and record scripts"

Outcome: **"Forms and records can be checked by small scripts"**.
Dashboard status: `on_qa`.

| Part of the outcome | State | Evidence |
| --- | --- | --- |
| A sandbox that runs a tenant's own small script | BUILT | `lib/letflow/engine/lua/script_runner.ex::Letflow.Engine.Lua.ScriptRunner` runs it; `lib/letflow/scripts/validation.ex::Letflow.Scripts.Validation` checks the manifest, the stored test cases and the dry-run input; `lib/letflow/scripts.ex::Letflow.Scripts` keeps the version registry (draft, save, publish, retire, revoke, confirm, dry run). |
| A tenant writes, versions, tests and publishes a small script | BUILT at the API; **no screen** | `lib/letflow/routers/script_rules.ex::Letflow.Routers.ScriptRules` carries `GET /api/v1/script-rules`, `POST /api/v1/script-rules/:key/versions`, `POST /api/v1/script-rules/:key/versions/:version/publish`, `POST /api/v1/script-rules/:key/dry-run` and `POST /api/v1/script-rules/:key/form-validation-dry-run`. The business-process map says the same: the row `BP-DESIGNER-12` ("Write, test, publish and withdraw a business rule script") of `docs/bp/designer.json` lists those routes and carries `"forms": []` — no screen. Measured: `git grep -ln "script-rules" -- web/src` names 0 files. |
| A submitted form is checked by a script | BUILT, **behind an application switch that is off** | `lib/letflow/engine.ex::run_form_hook` runs the hook inside the locked completion transaction; `lib/letflow/scripts/form_validation.ex::Letflow.Scripts.FormValidation` runs the sandbox and turns the outcome into accept or refuse; the refusal answers 422 through `lib/letflow/api/response.ex::form_hook_refused`. The switch: `config/config.exs` sets `:form_validation_hook_enabled` to `false`, and no file of `config/` sets it at all — the test files turn it on at run time with `Application.put_env` (e.g. `test/letflow/definitions/human_task_validation_activation_test.exs`). The product's own UAT scenario says it: `test/fixtures/uat/scenarios/definitions/definitions-1-form-validation-script-accepted.yaml` — "The feature is behind a switch that is OFF by default ... The switch is an application setting, not an API: no step can turn it on." |
| A form step names its check script | BUILT in the definition model AND at the API; **no field to set it in the web** | `lib/letflow/definitions/graph.ex::check_human_task_validation_reference` refuses a HUMAN_TASK whose `validation_script_key`/`validation_script_version` pair names no published `form_validation` version; `lib/letflow/engine/pin_resolver.ex` collects the pins. The API carries the pair today: `PUT /api/v1/definitions/:id` and `PATCH /api/v1/definitions/:id` (`lib/letflow/routers/definitions.ex::Letflow.Routers.Definitions`) take the whole graph, and `Letflow.Definitions.update/3` validates it with `Letflow.Definitions.Graph.validate_node_attributes/1` — the very check that accepts the pair. The designer only READS the pair: `web/src/components/diagram/diagramConfig.ts::FORMAT_KEYS` lists `validation_script_key` among the attributes the diagram knows and `web/src/components/diagram/nodeSummary.ts` shows it, but `web/src/components/diagram/NodeEditPanel.tsx::NodeEditPanel` has fields for the label, the assignee, the SERVICE_TASK `script_key`/`script_version`, the duration and the edge condition — none for the validation pair. What is missing is the field, not the server capability. |
| A record is checked before it is saved | BUILT (API only) | `lib/letflow/entities/write_hook.ex::Letflow.Entities.WriteHook` runs the bound `entity_write` script and refuses the write; `lib/letflow/entities/records.ex` calls it on every write; `lib/letflow/entity_type_hooks.ex::Letflow.EntityTypeHooks` binds, rebinds and unbinds a published version to an entity type and `lib/letflow/routers/entity_type_hooks.ex::Letflow.Routers.EntityTypeHooks` exposes the routes (bind, unbind, dry run). This path carries no application switch, and the tenant's kill switch reaches it (`lib/letflow/scripts/entity_write.ex` reads `Letflow.Scripts.Policy.kill_switch_on?/1`). |
| A script runs after a record event | BUILT, **behind an application switch that is off** | `lib/letflow/routers/record_trigger_bindings.ex::Letflow.Routers.RecordTriggerBindings` answers 404 while the switch is off; `lib/letflow/record_triggers.ex::Letflow.RecordTriggers.enabled?/0` reads it; `config/config.exs` sets `:record_triggers_enabled` to `false`. |
| The tenant's script policy (its own off switch, separation of duties, the readable types) | BUILT at the API; **no screen**; the form-check path does not read the off switch yet (L08-S5) | `lib/letflow/routers/script_policy.ex::Letflow.Routers.ScriptPolicy` (read the policy, flip the tenant latch, set the separation of duties, set the readable types). **The latch is a KILL switch, and the tenant's scripts are ALLOWED by default**: the tenant-scoped migration `priv/repo/migrations/20261014000002_create_script_policy.exs::Letflow.Repo.Migrations.CreateScriptPolicy` inserts the singleton row (id 1) into every tenant schema with both latches `default: false`, and `lib/letflow/scripts/policy.ex::Letflow.Scripts.Policy.kill_switch_on?/1` is true only when a latch is true — "While on, dry-run, publish and (7c) every run are refused with `scripts_disabled`". A row that is ABSENT reads as on (fail closed), but that is a provisioning defect and not the state of a provisioned tenant: the router answers it with a 500 (`lib/letflow/routers/script_policy.ex`, "A missing policy row is a provisioning defect: never fabricated"). Only the API can flip the latch (`PUT /api/v1/script-policy/kill-switch`), and it needs `ScriptsPublish`. |

### True status: **building**

Why: the platform can run a tenant's small script, and it can hold one against a form and against a record, but
none of the parts a user would touch is reachable in the product. A user of the product on QA cannot write a script
(no screen), cannot switch the form check on (the application setting is off and no route reads it), cannot attach a
check script to a step (no field) and cannot kill its own tenant's scripts (no screen — the latch is a kill switch,
and it is off by default, so the tenant's scripts run until somebody turns it on through the API). The one path that
is live on QA — the pre-write record hook — needs a script written, published and bound through the API; no latch
has to be flipped first, because the tenant's scripts are allowed by default. `on_qa` requires a user to be able to
use the item on QA; that is not the case, so the dashboard's `on_qa` is stale.

### NOT built parts, and the slice that closes each

**L08-S1 — the script screen (write, test, publish a small script)** — buildable
- Acceptance criteria: a screen in `web/` lists the tenant's script versions (key, version, status) and opens one in
  an editor; the editor writes the source, the manifest and the stored test cases and saves a draft; the screen runs
  the dry run and shows the verdict (accept, or refuse with the field codes); the screen also runs the **stored test
  cases** on demand and shows each verdict — today they run only inside the publish action
  (`Letflow.Scripts.publish/7` refuses with `test_case_failed`), so the slice delivers a route that runs them on
  demand; the publish, retire and revoke actions are offered only to a holder of `ScriptsPublish` and a holder
  without it sees the action disabled with the reason; the screen is reachable from the menu of the company
  administration section and shows its refusals (invalid manifest, invalid hook kind, test case failed, scripts
  disabled) in the user's language.
- What it needs: the API that exists today (`lib/letflow/routers/script_rules.ex` — list, read, draft create/save/
  discard, publish, retire, revoke, confirm, dry-run, form-validation-dry-run), the permissions that exist today
  (`ScriptsWrite`, `ScriptsPublish` in `lib/letflow/api/authorization.ex`), the design system's list-and-detail
  pattern and a nav entry. The one gap the slice has to close itself: no route runs the stored test cases on demand
  (`lib/letflow/scripts.ex::Letflow.Scripts.publish/7` is the only caller of the private `run_test_cases/3`). No new
  permission, no new grant, no key, no money.

**L08-S2 — the designer binds a check script to a form step** — buildable
- Acceptance criteria: the step editor of a HUMAN_TASK offers the check-script key and version; it lists the
  published `form_validation` versions of the tenant; saving writes the `validation_script_key`/
  `validation_script_version` pair on the node; the server's own refusals (an unknown key, a version of another kind,
  a pair of which only one half is given) are shown at the field; the node shows the bound script in the read-only
  details panel it already has.
- What it needs: the pair the model already accepts (`lib/letflow/definitions/graph.ex`), the published-version list
  of the script API and the editor panel of the designer. An API caller can already bind the pair — `PUT
  /api/v1/definitions/:id` and `PATCH /api/v1/definitions/:id` take the whole graph and
  `Letflow.Definitions.update/3` validates it with `Letflow.Definitions.Graph.validate_node_attributes/1` — so this
  slice adds the editor field and the published-version list, not a server capability. No new permission, no grant,
  no key, no money.

**L08-S3 — the screen that binds a script to a record type and to a record event** — buildable
- Acceptance criteria: a screen lists the entity types of the tenant with the script bound to each and the event
  bindings; an administrator binds a published `entity_write` version to a type and a published version to an event
  and removes the binding; the screen runs the dry run of the bound script on sample input and shows what it derived
  or which code it refused; a designer without `ScriptsPublish` sees the bind action disabled with the reason.
- What it needs: the API that exists today (`lib/letflow/routers/entity_type_hooks.ex`,
  `lib/letflow/routers/record_trigger_bindings.ex`), the permissions that exist today, and a place in the menu.
  The record-event half of the screen answers 404 while `:record_triggers_enabled` is off
  (`lib/letflow/routers/record_trigger_bindings.ex::Letflow.Routers.RecordTriggerBindings`), so that half of the
  screen depends on L08-S6 (the owner's release call); the entity-type half works today. No new permission, no
  grant, no key, no money.

**L08-S4 — the screen that turns the tenant's own scripts on and off** — buildable
- Acceptance criteria: a screen shows the tenant's script policy (the kill switch, the separation of duties, the
  readable types) and says which way the kill switch stands — **ON means the tenant's scripts are killed** (the
  dry run, the publish and every run are refused with `scripts_disabled`), **OFF means they may run**; the kill
  switch can be flipped with a reason and the refusal of the server is shown; the screen says that a tenant whose
  policy row is missing is a provisioning defect (the API answers 500), not a state the user can toggle.
- What it needs: the API that exists today (`lib/letflow/routers/script_policy.ex` — `GET /api/v1/script-policy/`,
  `PUT /api/v1/script-policy/kill-switch`) and a nav entry. No new permission, no grant, no key, no money.

**L08-S5 — the tenant's own kill switch reaches the form check** — buildable
- Acceptance criteria: with the tenant's kill switch ON, a form completion whose node names a check script is
  refused with `scripts_disabled` and the script does not run; with the switch OFF the hook runs as it does today;
  the check is refused the same way as in the record hook, which reads
  `Letflow.Scripts.Policy.kill_switch_on?/1` already (`lib/letflow/scripts/entity_write.ex`).
- What it needs: the form-check path (`lib/letflow/scripts/form_validation.ex::Letflow.Scripts.FormValidation` and
  the hook call in `lib/letflow/engine.ex::run_form_hook`), which never reads the tenant's kill switch today, and the
  existing switch function. No new permission, no grant, no key, no money. This slice has no effect while
  `:form_validation_hook_enabled` is off (the hook does not run at all); it is a prerequisite of L08-S6.

**L08-S6 — the switches that let the form check and the record-event trigger run** — **needs the owner**
- Acceptance criteria: `:form_validation_hook_enabled` and `:record_triggers_enabled` are turned on in the shipped
  configuration, the UAT scenario of the product (`definitions-1-form-validation-script-accepted`) runs green with
  the switch on, and a tenant that has bound a check script sees the form completion refused with the script's own
  code.
- What it needs: **an owner decision.** Both switches are off by default on purpose — `config/config.exs` says of
  the first one: "Default off: F-1 alone would let a tenant publish and bind a script that no slice runs yet", and
  every slice of that record is now delivered — but turning them on puts a tenant's script inside every form
  completion and every record event of every tenant, and that is a release call, not a code detail (see "The rule
  for the switches" below). The slice also depends on L08-S1, L08-S2 and L08-S3 (a user has to reach the feature
  before the switch is worth turning on) and on L08-S5 (the tenant's own kill switch must reach the form check
  first). No grant, no key and no money are needed; the owner's answer is.

---

## The rule for the switches of this audit

One rule, applied to every switch named in this report (`:form_validation_hook_enabled`,
`:record_triggers_enabled` and `:tenant_logo_upload_enabled`): **the team delivers the code behind a switch; the
owner decides when the flag is turned on.** The product's own convention says so: the PR that delivers the feature
states that the flag is OFF in QA after auto-CD (`docs/requirements.yaml`, REQ-590 criterion 11 and REQ-591
criterion 9 — both of the logo feature), and `config/config.exs` says of the logo switch that "the routes answer
the ordinary 404 until a deployment turns it on". A flip is therefore a release act, not a line of code a task may
change on its own: every switch flip in this report is marked "needs the owner" for that one reason, not for a
different one per switch. Both items name a switch, and both apply the rule the same way.

---

## Item L-09 — "Tenant branding and logo"

Outcome: **"A tenant sees its own logo and colours"**.
Dashboard status: `on_qa`.

| Part of the outcome | State | Evidence |
| --- | --- | --- |
| The tenant stores its own brand colours | BUILT | `lib/letflow/identity/tenant.ex::Letflow.Identity.Tenant` keeps the settings map; its `brand_colors` sub-vocabulary is `primary` and `secondary` and every value must be a 6-digit hex colour that passes the contrast check; the check lives in `lib/letflow/identity/tenant.ex::validate_brand_colors`. |
| An administrator sets the colours | BUILT (API and screen) | `lib/letflow/routers/tenant_settings.ex::Letflow.Routers.TenantSettings` (`PATCH /api/v1/tenant/settings`) writes the allowed keys, refuses an out-of-scope key and records the refusal in the activity log; the screen is `web/src/pages/admin/AppearanceSettingsPage.tsx::AppearanceSettingsPage` — one colour input, one mutation call, the contrast refusal shown as the server's own message. |
| Every user of the tenant sees the colours | BUILT | `lib/letflow/routers/tenant_config.ex::Letflow.Routers.TenantConfig` serves the closed `branding` block (`app_name`, `logo_url`, `brand_colors`) from the tenant's own settings; `web/src/theming/BrandingProvider.tsx::BrandingProvider` reads it for the signed-in session's tenant; `web/src/theming/applyBranding.ts::applyBrandingColors` writes the closed allowlist of CSS custom properties and derives the dark-theme partners, refusing a colour that cannot carry readable text. The shell draws the name in `web/src/components/layout/AppShell.tsx::AppShell`. |
| The tenant stores its own logo | BUILT, **behind an application switch that is off** | `lib/letflow/identity/tenant_logo.ex::Letflow.Identity.TenantLogo` keeps one row per tenant schema (type, size, hash, bytes), checks the declared type, the size, the file signature and the attachment scanner before anything is stored, and writes one audit entry without the bytes; `lib/letflow/routers/tenant_logo.ex::Letflow.Routers.TenantLogo` exposes `PUT /api/v1/tenant/logo` and `DELETE /api/v1/tenant/logo`. The switch: `config/config.exs` sets `:tenant_logo_upload_enabled` to `false` and no file of `config/` turns it on — with it off both routes answer the ordinary 404. |
| An administrator uploads and removes the logo | BUILT (screen), behind the same switch | `web/src/pages/admin/CompanyLogo.tsx::CompanyLogo` (drop zone, type and size checked on the client, the server checks them again with the signature) inside the appearance screen; its own message says that a 404 means the logo feature is off on this installation. |
| Every user of the tenant sees the logo | BUILT, behind the same switch | the uploaded logo replaces `branding.logo_url` in both tenant-config answers (`lib/letflow/identity/tenant_logo.ex::Letflow.Identity.TenantLogo.public_path/2`), the public read is `GET /api/tenant-config/logo`, and the shell draws the image in `web/src/components/layout/AppShell.tsx::AppShell`. The sign-in page carries no branding: `web/src/pages/LoginPage.tsx::LoginPage` does not read the branding context. |
| The mobile tier shows the tenant's logo and colours | **NOT BUILT** | `apps/mobile/lib/api/api_client.dart::TenantBranding` parses `logo_url` and `primary_color` out of the mobile tenant-config, and nothing else reads them: the mobile theme takes its colours from the Letflow palette in `apps/mobile/lib/design_system/letflow_theme.dart::letflowTheme`. The tier itself is built: `.github/workflows/cd-pwa-web.yml` builds the Flutter web bundle on every change under `apps/mobile/` and publishes it as an artifact for infra to serve — but nothing in it renders the branding. |
| The administrator can FIND the appearance screen | **NOT BUILT** (the screen has no entry point) | `web/src/router.tsx` routes `admin/appearance` to `AppearanceSettingsPage`, but no file of `web/src` links to it: the only occurrences of the path are the route itself and two test files. The nav list of the shell (`web/src/components/layout/AppShell.tsx::AppShell`, the `NAV_ITEMS` block) has no entry for it, and `docs/design-system/navigation-exceptions.md` claims "Appearance link in the shell settings menu" — a link that does not exist in the code. |
| The printed documents carry the tenant's logo and colours | **NOT BUILT** | the print path knows the key `tenant.logo` (`lib/letflow/documents/form_template/keys.ex::Letflow.Documents.FormTemplate.Keys`) but prints it blank on every form: `lib/letflow/documents/form_template/filler.ex::Letflow.Documents.FormTemplate.Filler` puts an empty string under that key. The field is left out of the catalogue on purpose — the moduledoc of `lib/letflow/documents/form_template/fields.ex::Letflow.Documents.FormTemplate.Fields` says "`tenant.logo` is left out: the filler always prints it blank, so listing it would promise a logo that never prints". No file of the print path names a brand colour, so a printed form carries the Letflow look whatever the tenant sets. |

### True status: **building**

Why: the colours work end to end and a user of the tenant sees them after signing in, but the administrator cannot
find the screen that sets them (no entry point, and the exceptions page names a link that is not there), and the
logo half of the outcome is off: with `:tenant_logo_upload_enabled` false in the shipped configuration, the upload
route answers 404 and no tenant can have a logo at all. The mobile tier and the printed documents do not carry the
branding either. `on_qa` requires a user to be able to use the item on QA; a tenant can set a colour on QA today
only by typing the URL of a screen that no menu offers, and cannot use the logo at all, so the dashboard's `on_qa`
is stale.

### NOT built parts, and the slice that closes each

**L09-S1 — the logo switch on** — **needs the owner**
- Acceptance criteria: `:tenant_logo_upload_enabled` is turned on in the shipped configuration; the upload and the
  removal answer 200 on a tenant that holds `TenantSettingsManage`; the public read `GET /api/tenant-config/logo`
  answers the stored bytes; a tenant without a logo answers the one 404 it answers today.
- What it needs: **an owner decision** — the flag is the owner's release call (see "The rule for the switches" above:
  the product's own convention is that the flag stays OFF in QA after auto-CD, and `config/config.exs` says the
  routes answer 404 "until a deployment turns it on"). Everything else is ready: one line of configuration and the
  tests that already exist for the routes. No new permission, no grant, no key, no money. The slice should be queued
  after L09-S2, so that a tenant has an entry point to the screen when the switch is turned on.

**L09-S2 — the appearance screen in the menu** — buildable
- Acceptance criteria: the shell's company-administration section carries an entry that opens the appearance screen;
  the entry is shown to a holder of `TenantSettingsManage` and hidden from one without it; the entry in
  `docs/design-system/navigation-exceptions.md` is either true or the row is dropped from that table.
- What it needs: the nav block of `web/src/components/layout/AppShell.tsx::AppShell`, the permission that exists
  today, and the correction of the exceptions table. No new permission, no grant, no key, no money.

**L09-S3 — the mobile tier shows the tenant's logo and colours** — buildable (queue it with the mobile tier)
- Acceptance criteria: the mobile app draws the tenant's logo and its primary colour from the branding block it
  already parses; the mobile theme takes the tenant's primary colour as its seed; the sign-in screen of the mobile
  app shows the tenant's logo.
- What it needs: the screens of the mobile tier (the tier is built as a web bundle on main and published for infra
  to serve, but its branding is never rendered), the design of the mobile tier in `docs/mobile/`, and the branding
  block the app already parses. No new permission, no grant, no key, no money — but the operator should queue this
  slice with the mobile tier and not with the branding item alone.

**L09-S4 — the printed documents carry the tenant's branding** — buildable
- Acceptance criteria: a printed document of a tenant carries that tenant's logo and its primary colour; a tenant
  without a logo prints as it prints today; the print path reads the branding of the tenant that owns the document
  and never of another tenant.
- What it needs: the print path (`lib/letflow/documents/form_template/filler.ex::Letflow.Documents.FormTemplate.Filler`
  and the layout modules under `lib/letflow/documents/`) and the tenant's branding block. No new permission, no
  grant, no key, no money.

---

## Left over:

Left over: L08-S1 — the script screen: write, test and publish a small script (buildable).
Left over: L08-S2 — the designer binds a check script to a form step (buildable).
Left over: L08-S3 — the screen that binds a script to a record type and to a record event (buildable).
Left over: L08-S4 — the screen that turns the tenant's own scripts on and off (buildable).
Left over: L08-S5 — the tenant's own kill switch reaches the form check (buildable).
Left over: L08-S6 — the switches that let the form check and the record-event trigger run (needs the owner).
Left over: L09-S1 — the logo switch on (needs the owner).
Left over: L09-S2 — the appearance screen in the menu (buildable).
Left over: L09-S3 — the mobile tier shows the tenant's logo and colours (buildable; queue it with the mobile tier).
Left over: L09-S4 — the printed documents carry the tenant's branding (buildable).

## Measured at `2e12c7fe2`

- `git grep -ln "script-rules" -- web/src` → 0 files: no screen of the web app names the script registry.
- `git grep -ln "ScriptsWrite\|ScriptsPublish" -- web/src` → 0 files outside `web/src/auth/access/fixtures.ts`:
  the permissions exist, no screen uses them.
- `git grep -n "form_validation_hook_enabled\|tenant_logo_upload_enabled" -- config/` → 2 lines, both in
  `config/config.exs`, both `false`; `config/runtime.exs` turns neither on. No file of `config/` sets
  `:form_validation_hook_enabled` at all — the test files turn it on at run time (`Application.put_env`).
- `git grep -n "admin/appearance" -- web/src` → the route in `web/src/router.tsx` and two test files; no link.
- `git grep -c "record_triggers_enabled" -- config/config.exs` → 1 line, `false`.
- `git grep -ln "kill_switch_on?" -- lib/` → 6 files: the two design records, `lib/letflow/scripts/policy.ex` (the
  reader), `lib/letflow/scripts.ex`, `lib/letflow/scripts/entity_write.ex` (the record hook) and
  `lib/letflow/scripts/runtime.ex`. `lib/letflow/scripts/form_validation.ex` is not among them: the form-check
  path never reads the tenant's kill switch.

## What this audit did not verify

- No product was run. Every statement above is read from the code of the revision named at the top; the switches
  are read from the configuration that the CD workflow deploys (`config/config.exs`, `config/runtime.exs`), not from
  a running QA instance.
- The UAT scenarios of the product that cover these parts exist as files
  (`test/uat/processes/BP-DESIGNER-12-script-rules.json`, `test/uat/processes/BP-DESIGNER-10-entity-type-hooks.json`,
  `test/fixtures/uat/scenarios/definitions/definitions-1-form-validation-script-accepted.yaml`); this audit did not
  read their verdicts and does not claim they were played on QA.
- The secondary brand colour is stored by the server and sent to the browser, and no component of the web reads it
  (`web/src/theming/brandingDefaults.ts::BRAND_COLOR_CSS_PROPERTY` says so itself). That is a state of the design
  system, not a missing part of this outcome, so it carries no slice here.

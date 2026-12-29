# HR slice H1: the module shell and the employee card (design, HR build slice 6, D-276)

Written 10 Dec 2026 by the business analyst (task T-4377). **A design page: docs only, no code, nothing installed, no tenant
created.** The tenant `sss-co` is created only when H1 is built (D-265); this task creates nothing on any host.
Read at the product trunk of 10 Dec 2026 (commit `d9a3ff8bc`, the merge of P-1); every `file:line` below was opened on it.

**Built state of 14 Dec 2026 (owner, D-276 point 1, task T-4555):** this page designed the Chief HR Officer as a **list of
named users** (section 3.2 and the two routes of section 7, row B2). The owner has ruled that the HR module follows the NORMAL
model: there is no parallel list of people, the tenant administrator grants the HR permission to a **ROLE** and every user who
holds that role gets the HR menu, the HR processes and the HR data. The list, its two routes and its screen are GONE; the
grant is a role grant of the platform's per-tenant overlay (`lib/letflow/api/tenant_grants.ex`), and the screen is the role
picker of the Users and groups page. This page stays as the design record of what H1 was; the built state is
[BP-HR-02](../hr.json) of the map.

**Scope change of 10 Dec 2026 (owner, D-277):** masking, encryption at rest, a reveal action, a read log of personal fields and
field-level restriction work are **POSTPONED** by the owner and are **not** part of H1 (the first scope list of this task named
"masking (P-2)" for H1; the owner's later order D-277 of the same day removed it: it is a postponed item, not work; H1 itself
is [hr-audit-2026-12.md](hr-audit-2026-12.md) section 2 row 6). The IIN and the identity document number are ordinary fields under the normal permission model. What H1 keeps:
the HR permission P-1, the normal change log of records, the Company signer with a date range.

**Sources read for this page:** [README.md](README.md) (V4), [entities.md](entities.md) 1.1, 1.2, 1.11, [controls.md](controls.md)
sections 4 and 5, [first-slice.md](first-slice.md) (H1 row), [uat-outlines.md](uat-outlines.md) U-11 to U-13, the audit
[hr-audit-2026-12.md](hr-audit-2026-12.md) sections 1.1, 1.6, 1.8 and 2, the browser scenario format
[../uat-browser-scenario-format.md](../uat-browser-scenario-format.md), and the code named in each section. The owner's sample
documents (outside every repository) were **not** needed for H1 and were not opened in this task; no name, number or personal
datum of any real person is in this page. All sample values below are invented ("Employee A", personnel number 000000).

## 0. What H1 delivers, in one paragraph

A common module `hr` that a tenant administrator installs in any company (it needs the `org` module). After install, the
administrator names the users who are Chief HR Officers (himself or others): only they hold the HR permission `HrAccess`. The
Chief HR Officer opens **HR > Employees**, creates an employee (the org employee record plus its HR card), fills the card
(the personal-sheet data of entities.md 1.2), and reads the card's **History** (every change: who, when, field, old value, new
value). The Chief HR Officer also keeps the **Company signer** (the Director: name, title, valid from, valid to) that the later
order prints read for a date. Nobody else (the tenant administrator without the grant included) sees an HR card through any route.

## 1. Rule of thumb (D-223) for each flow of H1

| Flow | Side of the rule | Why |
|---|---|---|
| Install the module | function (no human decision inside it) | one administrator action, one transaction (`Letflow.Modules` install) |
| Name or remove a Chief HR Officer | document form, not a process (refinement 1) | one form, no routing, no waiting; an audit line per change |
| Create and change an employee card | document form, not a process (refinement 1) | the HIRING PROCESS that routes these steps is H3; in H1 the card is edited directly |
| Keep the Company signer | document form (refinement 1) | one list with date ranges, no approval |
| Change log of a card | function | written by the record's own versioned history on every write |

No flow of H1 is a business process with routing; the first one is the hiring process of H3. Each H1 form becomes a step's
screen in H3 (the card is the "personal sheet" step, entities.md 1.8).

## 2. CORE and TENANT CUSTOMIZATION (D-251, D-252)

**Practice followed:** a personnel file per employee with a controlled change history, least privilege for personal data, and one
authorised signatory per period. Sources: (S1) Labour Code of the Republic of Kazakhstan of 23 Nov 2015, the chapters on the
employer's documents and personal data of the employee (**UNVERIFIED**: no article text read; the official site returned no text
on 7 Dec 2026, first-slice.md); (S4) Law of the Republic of Kazakhstan on personal data and its protection (**UNVERIFIED**, not
opened); (S7) ISO/IEC 27001:2022 Annex A control 5.15 access control and 8.15 logging (**UNVERIFIED** clause texts, not opened);
(S8) ISO 9001:2015 clause 7.5.3 control of documented information (**UNVERIFIED** clause text). Four sources, all UNVERIFIED;
none of them sets a field of H1 on its own: the fields come from the owner's documents as entities.md 1.2 lists them.

| CORE (as in the books) | TENANT CUSTOMIZATION |
|---|---|
| one card per employee; the personnel number is unique | which optional card fields the company fills (all optional except the four marked required in 4.2) |
| personal data is read by the HR role only (least privilege) | WHO holds the HR role: the administrator names the users (upgrade-safe: stored per tenant, never written by an upgrade) |
| every change is kept with who, when, old and new value | nothing: the history cannot be switched off |
| one signer per company per date; a change of signer applies from a date | the signer's title text ("Director", "CEO", README) |
| no deletion of a card (В9: no erase function) | nothing |

**Deviation flagged (D-253):** the platform has no per-USER permission grant; its grant overlay is per ROLE
(`lib/letflow/api/tenant_grants.ex`, `Authorization.grantable/0` at `lib/letflow/api/authorization.ex`, which lists
`TENANT_ADMIN: [:HrAccess]`). A role-wide grant gives HR to EVERY tenant administrator and cannot give it to the Chief Accountant
who is not an administrator, so it cannot carry the owner's answer "he may grant it to himself or to others" (D-276 option A).
H1 therefore adds a **per-user list of Chief HR Officers** in the module's own tenant row (section 3.2). Reason: a missing
extension point (no user-level grant). Options were (a) this list in the module row (chosen: module-local, no new core role,
upgrade-safe); (b) a new built-in role `HR_OFFICER` (a core change that moves every role pin; not chosen); (c) the role-wide
TENANT_ADMIN grant only (does not meet "to others"; not chosen). The role-wide `grantable/0` entry of P-1 stays as it is and is
not wired to a stored switch in H1. **For the PM:** this is a design decision taken without the owner, as the task orders.

## 3. Access

### 3.1 Who may do what in H1

| Actor | Permission | May |
|---|---|---|
| Tenant administrator (TENANT_ADMIN) | `ModulesManage` (install), `RoleGrantsManage` (the officers list) | install `hr`; add or remove a user in the Chief HR Officer list (himself included); NOT read a card unless he is in the list |
| Chief HR Officer (any tenant user in the list) | `HrAccess` (added at the request edge for listed users only) | list, create and change employee cards; read their history; keep the Company signer |
| Any other user, the tenant auditor included | none | nothing of HR |

The permission names are on main: `ModulesManage` guards the install route (`lib/letflow/routers/tenant_modules.ex::POST /api/v1/tenant/modules`);
`RoleGrantsManage` guards the role grants of BP-TENANT-ADMIN-10 (`docs/bp/tenant-admin.json`, that entry's refusals); `HrAccess`
is held by no built-in role (`lib/letflow/api/authorization.ex`, the moduledoc lines of T-4373).

### 3.2 The Chief HR Officer list (decision of this design)

- Stored in the `hr` module's tenant row (`tenant_modules.settings`, key `hr_officers`: a list of tenant user ids), the same place
  the storekeeper grants live for `assets` (`lib/letflow/api/tenant_grants.ex`). An upgrade never writes it (the rule of
  `lib/letflow/api/tenant_grants.ex`). Empty after install: **nobody has HR until the administrator names someone.**
- At the request edge a caller whose user id is in the list gets `:HrAccess` in the access context; a missing, uninstalled or
  unreadable row reads as no grant (fail closed, as `lib/letflow/api/tenant_grants.ex` does for the role overlay).
- A user id that is not a user of the tenant is refused (as `create_employee` refuses `:user_not_found`, `lib/letflow/modules/org/org.ex`).
- Every add and remove writes one audit line: who, when, the user added or removed (no personal data).
- Routes (planned, not on main): `GET /api/v1/modules/hr/officers`, `PUT /api/v1/modules/hr/officers` (whole list, with a
  reason), both `RoleGrantsManage`.

### 3.3 Reads through generic routes

The generic entity read routes are guarded by `EntitiesQuery` and the per-type layer `Letflow.Entities.TypeAccess`
(`lib/letflow/entities/type_access.ex`: a type with an `entity_type_restrictions` row is hidden from every user without a
`user_entity_type_grants` row; `authorized?/3` at ), and the record history route reads through `RecordHistory.visible?/5`
(`lib/letflow/entities/record_history.ex`), whose first check is `TypeAccess`. A tenant administrator holds
`EntitiesQuery`, so **the install writes one restriction row per HR type and no grant rows**: the HR types are then invisible to
every generic read, and HR data is read only through the HR routes that check `HrAccess`. Being in `manages_entity_types` alone
stops generic WRITES (`entity_type_managed`, as the org module's moduledoc says at `lib/letflow/modules/org/org.ex`), not
reads; the build task B1 proves both with a test (a TENANT_ADMIN query and history call on an HR type get the same answer as an
unknown type). This is the normal permission model applied to a new type, not field-level work.

## 4. Data

### 4.1 Types the module ships (one pack, like `priv/modules/org/pack.json`)

| Type (planned name) | One row is | Fields | Notes |
|---|---|---|---|
| `hr_employee_card` | the HR card of ONE org employee | `org_employee_id` (unique, foreign key to `org_employee`), the fields of 4.2 | managed by the module; restricted (3.3) |
| `hr_company_signer` | one signer period of one company | `legal_entity_id` (foreign key to `org_legal_entity`), `name`, `title`, `valid_from`, `valid_to` (empty = open) | managed; restricted |

The org employee record (`priv/modules/org/entity_definitions/org_employee.json`: code, full_name, org_unit_id, position_id,
user_id, active, import key) stays as it is: its `code` is the personnel number (entities.md 1.2, A-29) and its `full_name` is
kept equal to "Surname Name Patronymic" by the HR write (A-30). H1 does not change the org module.

### 4.2 The card fields (entities.md 1.2; no field is masked or encrypted, D-277)

Required at create: surname, name, gender, status. Optional: patronymic, birth date, birth place, citizenship, identity document
(kind, number, issuer, issue date), IIN, registration address, residence address, family data (text), education (text),
pensioner flag, disability flag. Status is one of `candidate`, `working`, `dismissed`; in H1 the officer sets it by hand (H3 and
H4 set it by the hiring and dismissal orders and then the hand edit is closed). The deduction ticks (В11) belong to the tax
statement of H3, not to H1.

Rules (each a refusal that writes nothing):
- IIN: exactly 12 ASCII digits when given. **UAT assumption, to be confirmed by the process owner** (no control digit; the same
  rule as the company `bin` of the org module, `lib/letflow/modules/org/org.ex`).
- Birth date not in the future; identity issue date not before the birth date.
- One card per org employee (`org_employee_id` unique).
- Same surname, name and patronymic as another card: a WARNING in the answer, not a refusal (A-31).
- A card of status `dismissed` is read-only in H1's screens (В9: no erase function; data kept).

### 4.3 The change log

The card is a versioned record: every create and change is an event of the record, and the record history reads those events
(`RecordHistory.events_page/5`, `lib/letflow/entities/record_history.ex`). The HR module serves that history at its own
route (`GET /api/v1/modules/hr/employees/:id/history`, planned) to `HrAccess` holders, as rows of who, when, field, old value,
new value (the old value is the previous event's value). The append-only AUDIT chain gets the fact and the changed field NAMES,
never values, as the org module already does for the employee name (`lib/letflow/modules/org/masters.ex`): the chain
cannot be erased, a card's history can be read by the HR role. No read log (D-277).

### 4.4 The Company signer

- One open MAIN period per company at a time; main periods of one company never overlap (refusal `signer_period_overlap`, name
  chosen here, planned). Since T-5366 other signers may overlap and start on the same day.
- Adding a new main signer from a date closes the open main period the day before, in one write (A-9: "a change of signer is a change from
  a date").
- A function `signer_on(prefix, legal_entity_id, date)` (planned) answers the signer of that date, or none. H2 and H3 print with it.
- No fallback to the tenant settings `signatory_name` / `signatory_title`
  (`lib/letflow/identity/tenant_settings.ex`): those are one signer with no date and serve the stock and asset forms;
  HR does not read them. A date with no signer prints an empty signature line (later slices).
- The signer table is shown on the EXISTING legal-entity record, as its tab `Signers` (owner rule of 15 Dec 2026, the
  standard practice items 7 and 8): the Company signer is a SETTING of the company, so it has no screen and no entry of the
  menu of its own. The tab shows only when the `hr` module is installed in the company and the caller holds `HrAccess`;
  the org module reads the list of the contributions from the provider of the registry
  (`web/src/components/routing/RecordPanelsProvider.tsx`) and imports no code of the HR
  module. The routes stay `GET`, `POST /api/v1/modules/hr/signers` (the periods of the company of the record).

## 4.5 What the platform already has for this

The Company signer is a dated setting of one record of another module, so the platform's own parts answer most of it.

| What is needed | What the platform has | Reused or deviates |
|---|---|---|
| A record of a company (the legal entity) that carries a dated setting | the legal-company record of the org module: the tree on the left, the record in the detail panel (`web/src/modules/org/LegalEntitiesPage.tsx`, `OrgScreen`/`OrgDetail`) | REUSED: the record and its panel are the ones of the org module; the HR module adds no screen |
| A second pane of that record (the tab `Signers` next to the data of the company) | the tab strip of a detail panel (`web/src/components/ui/listDetail/DetailTabs.tsx`, T-1954) and the tabs of the asset card (`web/src/modules/assets/AssetCardForm.tsx`) | REUSED: the same `DetailTabs` the asset card uses |
| A way for one module to add a pane to the record of another, without the host importing the guest | the registry of the modules (`web/src/modules/registry.ts`), the one file that imports module code (0039 D3); it now also holds the list of the contributions `RECORD_PANELS` and hands it to the screens through the provider `web/src/components/routing/RecordPanelsProvider.tsx` | DEVIATES (a new kind of entry in the registry, and a new core file): the org module may import the core and the types, but no other module's code (the lint rules of the web eslintrc.json refuse it), so the contribution is declared in the HR module (`web/src/modules/hr/recordPanels.tsx`) and the registry hands it to the host through the provider. The host may NOT import the registry: the registry imports every module, so the import would close a cycle and the route table of every module would come out empty (the screens would answer "no route matched"). The provider is why the list travels as a value and not as an import |
| A list of the periods of one company, dated | the list of the periods of the tenant, filtered by the company (`GET /api/v1/modules/hr/signers?legal_entity_id=`, `Letflow.Modules.Hr.Signers.list/2`) | REUSED: the server filters, so the pane of one company never holds the periods of another |
| The permission of the Chief HR Officer, per user | `HrAccess` at the request edge (`Letflow.Api.HrOfficers`, row B2) and the access answer of the SPA (`GET /me/access`, row W3) | REUSED |

## 5. Screens, routes and the nav

All screens are under the module guard (`web/src/modules/registry.ts` lists the modules; a new entry `hrModuleDefinition`
is appended at the end). Labels below are the English texts of the build task; the ru and kk texts came with its catalogue. The
screens and their browser scenarios are built (task W2, `web/src/modules/hr/`), so these labels exist in `web/src` today.

| Screen (path) | Nav label | Guard | Uses (routes; a planned screen says so in its row) |
|---|---|---|---|
| `admin/hr/officers` | "HR officers" | `HrOfficersManage` | `GET` and `PUT /api/v1/modules/hr/officers` |
| `admin/hr/employees` (list, search by personnel number, surname or IIN as a plain exact match; the switch "Show archived" adds the archived cards) | "Employees (HR)" | `HrAccess` | `GET /api/v1/modules/hr/employees` |
| `admin/hr/employees/new` (create: the personnel number, the unit, the position, the required card fields) | - (from the list) | `HrAccess` | `POST /api/v1/modules/hr/employees` |
| `admin/hr/employees/:id` (card, tabs "Card" and "History"; the action "Archive" with its reason, the action "Restore") | - (from the list) | `HrAccess` | `GET`, `PATCH /api/v1/modules/hr/employees/:id`, `GET .../:id/history`, `POST .../:id/archive`, `POST .../:id/restore` (T-4742) |
| the tab `Signers` of the legal-company record (the periods of the company, "New signer from a date"; the Company signer is a setting of the company, so it has no screen and no entry of the menu of its own — owner rule of 15 Dec 2026) | "Signers" (the tab of the record) | `HrAccess` | `GET`, `POST /api/v1/modules/hr/signers` |
| Install | (existing) the modules screen of the tenant administrator | `ModulesManage` | `POST /api/v1/tenant/modules` (`lib/letflow/routers/tenant_modules.ex::POST /api/v1/tenant/modules`, mounted at `lib/letflow/plugs/api_pipeline.ex`, on main) |

The three routes are ONE screen (owner order of 14 Dec 2026, the rule 2a of the design system): the list of the cards is
the ListDetail of the platform, the card and the create form are its detail pane. The route names what the pane holds:
`admin/hr/employees` shows the list alone, `admin/hr/employees/new` opens the create form in the pane,
`admin/hr/employees/:id` opens the card of that id in the pane, so a link and a reload keep the record open. All three
routes render one element (`web/src/modules/hr/hrRoutes.tsx`), so the screen stays mounted when the address changes: the
search of the list survives a click on a row, and a close does not open the first card again. The create needs the
personnel number of the employee (`code`): the server refuses a create without it
(`Letflow.Modules.Org.People.prepare_create_employee/3`), and the unit is required as well.

Detail and new routes go into `docs/design-system/navigation-exceptions.md` in the web task (only list routes are in the nav).
The two routes of the employee cards are there: they open a pane of the list screen, not a screen of their own.
Answers: a caller without `HrAccess` gets 403 on the list routes and 404 on a card id, the same 404 as an unknown id (INV-5).

The approval setting of the module (D-262, controls.md section 3) needs nothing in H1: the existing per-module approval route
table accepts any INSTALLED module (`lib/letflow/approval/routes.ex`), so `hr` gets its row as soon as it is
installed. H2 reads it.

## 6. Browser scenario outlines (D-275; one file per screen, written by the web build task)

Each becomes `test/uat/browser/BP-MASTER-<n>-<name>.json` in the format of `docs/bp/uat-browser-scenario-format.md`
(`"mode": "browser"`, `"language": "ru"`, viewport `1440x900`), played by the generic driver; its first nightly verdict goes to
the PM. They are written in the build task that adds the screen, because the format checks every label against the catalog
(section 4 of the format page) and the labels do not exist yet. Data: invented ("Employee A"), created by the API steps of the
file and cleaned by them.

| Planned file | Actor | Steps (business words) | Expected |
|---|---|---|---|
| `BP-MASTER-23-hr-officers.json` | tenant administrator | open "HR officers"; add a second test user with a reason; save; open the list again; remove the user; save | the row appears and disappears; the audit shows two lines; cleanup: the list is restored to its start value |
| `BP-MASTER-24-hr-employee-create.json` | Chief HR Officer | open "Employees (HR)"; "New"; fill unit, position, surname, name, gender, status "candidate"; save | the list row shows the personnel number and the short name; a second create with the same full name shows the warning text; a bad IIN (11 digits) shows a readable refusal under the IIN field |
| `BP-MASTER-24-hr-employee-card.json` | Chief HR Officer | open the card of the employee created by the API step; change the residence address; save; open "History" | History shows one row with who, when, the field, the old and the new value |
| `BP-MASTER-25-hr-signer.json` (the file of the map is `BP-HR-04-hr-signer.json`) | Chief HR Officer | open the legal companies; open the record of the company of the run and its tab "Signers"; add a signer from a date; add a second from a later date | the first period is closed the day before the second; an overlapping date is refused with a readable sentence |
| (refusal step, one per group, D-275 style) | tenant administrator NOT in the list | open `hr/employees` by address | the not-found page; nothing changed |

## 7. Build tasks of the slice (order, files, size; each under about 500 lines and 15 files)

| # | Task (planned title) | Files (planned) | Needs | Size |
|---|---|---|---|---|
| B1 | feat(hr): the module shell: `hr` module, its pack with the two types, install with restriction rows, the bp area | `lib/letflow/modules/hr/hr.ex`, `priv/modules/hr/entity_definitions/*.json`, `priv/modules/hr/pack.json`, `priv/modules/hr/generate_pack.exs`, `config/config.exs` (module list), `scripts/uat/bp_inventory.py` (`AREAS` gets `"hr": {"modules": ["hr"]}`), `docs/bp/hr.json` (moves BP-MASTER-22..25 into BP-HR ids), tests; pins: the module-count literals and `previous_pack_test.exs` `@tested` map | P-1 merged (`d9a3ff8bc`) | ~400 lines, ~12 files |
| B2 | feat(hr): the Chief HR Officer list and `HrAccess` at the request edge | `lib/letflow/api/tenant_grants.ex` (or a new `lib/letflow/modules/hr/officers.ex`), the hr router (officers routes), tests incl. an INV-10 style test that another tenant's list never applies | B1 | ~350 lines, ~6 files |
| B3 | feat(hr): the employee card: create, list, read (one transaction: org employee + card) | `lib/letflow/modules/hr/cards.ex`, hr router, tests | B2 | ~450 lines, ~5 files |
| B4 | feat(hr): change a card and read its history (old and new values) | `cards.ex`, hr router, tests | B3 | ~300 lines, ~4 files |
| B5 | feat(hr): the Company signer with a date range and `signer_on/3` | `lib/letflow/modules/hr/signers.ex`, hr router, tests | B2 | ~300 lines, ~4 files |
| W1 | feat(hr): web module shell, nav, "HR officers" screen + its browser scenario | `web/src/modules/hr/*` (index, routes, messages en/ru/kk, officers page), `web/src/modules/registry.ts`, navigation-exceptions, nav count pins, `test/uat/browser/BP-MASTER-23-hr-officers.json`, shots | B2 | ~450 lines, ~12 files |
| W2 | feat(hr): employees list, create and card screens + their browser scenarios | `web/src/modules/hr/` pages, hook, tests, two browser files, shots | B4, W1 | ~500 lines, ~10 files (split list/create from card+history if it grows) |
| W3 | feat(hr): Company signer PANEL of the legal-entity record + its browser scenario (the owner rule of 15 Dec 2026 moved the screen into the record: no screen, no entry of the menu, no route of its own) | the panel of the HR module (`web/src/modules/hr/HrSignersPanel.tsx`), its contribution to the registry (`web/src/modules/hr/recordPanels.tsx`), the tab of the legal-company record (`web/src/modules/org/LegalEntitiesPage.tsx`), the catalogue, the harness states, the browser file, the tests, the shots | B5, W1 | ~300 lines, ~6 files |

B1 must land first (every task needs the module). B3/B4 and B5 may run in parallel after B2 but touch the same hr router: give
B5 `after` B4. Each backend task with a new route moves the route-count and scope pins (`length(snapshot) ==`) and needs the
security review (a tenant data path). After W1 to W3 merge, the tenant `sss-co` may be created (D-265) and the browser files run
nightly. If B1 cannot change `scripts/uat/bp_inventory.py` in its workflow, the area move goes to the operator as a lab or a
separate task; until then the BP entries stay in `docs/bp/master.json`.

## 8. Decisions taken here (for the PM, D-276: no question to the owner)

1. The Chief HR Officer is a per-user list in the module row, not a role (section 2, deviation flagged).
2. The HR types are hidden from the generic read routes by restriction rows at install (3.3).
3. The change log is the record's own history (values, HR-only route) plus the audit chain with field names only (4.3).
4. The signer is a separate HR type with periods; the tenant `signatory_*` settings are not read by HR (4.4).
5. IIN is 12 digits, no control digit: **UAT assumption, to be confirmed by the process owner**.
6. The HR approval setting is the existing per-module approval route; nothing new in H1 (section 5).
7. The BP entries sit in `docs/bp/master.json` (BP-MASTER-22 to 25) because the process map has no `hr` area yet and a map task
   may not edit `scripts/`; B1 moves them.

## 9. Postponed (owner, D-277, 10 Dec 2026), not part of H1

Masking of personal fields, encryption at rest, a reveal action, a read log of personal fields, the P-2 slice and field-level
restriction. Nobody builds them unless the owner asks.

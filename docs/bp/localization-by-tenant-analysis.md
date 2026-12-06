# Localization by tenant: one step, different rules in KZ and UA

Analysis only (owner handoff D-265, note 2). No code, no test, no tenant, no module install, no build task before
the owner's word (D-261, D-253). Written by the business analyst, task T-4189, 7 Dec 2026. Every file named below
was opened on origin/main of that day; "UNVERIFIED" marks a fact I could not open.
Personal data: the example documents of the HR folder were not copied; every value below is invented.

## One-page summary

**The question.** A tenant in Kazakhstan (KZ) and a tenant in Ukraine (UA) do the same business step (for example
"approve a leave order") but the rule inside differs: how many days, which calendar, how hours are rounded, how the
order is numbered, what the printed form says.

**What the platform has today (short).** It has per-tenant *data* switches (time zone, default language, currency,
number series, print-form templates, per-tenant approval switches, per-tenant script policy). It has **no tenant
country** and **no rule that is chosen by country**. KZ is the built-in default: the time zone defaults to
`Asia/Almaty`, the currency to `KZT`, the document period year is computed at a fixed UTC+5, and every official print
form shipped is a Kazakh form (see section 1).

**Three options** (full table in section 2):
- **A. Country pack of DATA**: a bundle of settings, tables, calendars, codes, rounding choices and print forms,
  installed per tenant. Cheap, safe, owner can read it. Cannot express a different *algorithm*.
- **B. Per-country IMPLEMENTATION of a named rule**: the core names a small rule ("count leave days"), ships one
  implementation per country, and the tenant country picks it. Handles real algorithm differences; each new
  country needs a developer and a release.
- **C. Tenant-written scripts**: the tenant writes the rule. Most flexible, least safe for legal rules; the platform
  already has the sandbox, but a legal rule would then be owned by whoever wrote the script.

**Recommendation: A first, B only for the few rules that data cannot express, C never for legal rules.** Build a
small "country pack" (data) selected by a new tenant setting *country*; where a pack needs a different algorithm,
the core defines a named rule with a fixed input and output, and the pack names which implementation to use. The
default stays KZ so no existing tenant changes (D-253: customization in the tenant is the aim; a core change is
flagged below with its reason).

**What HR needs now (KZ only), section 3.** Of the six items the wife named, **five are data** (days per year,
holiday calendar, timesheet form and codes, order numbering series, print legend) and **one is a small rule**
(round worked hours to whole hours). Nothing here needs option B or C yet. But **three things must change in the
core** before HR is built, each flagged in section 3.3: (1) the number of a cancelled order must be returned (today
a cancelled number is never reused), (2) the numbering year must follow the tenant time zone, not a fixed UTC+5,
(3) the platform has no working-calendar table.

**Decisions I need from the owner:** section 5 (open questions Q1 to Q7).

---

## 1. What the platform has TODAY (STEP 1)

Read on origin/main, 7 Dec 2026.

| Area | What exists | File |
|---|---|---|
| Tenant settings (closed list of keys) | Thirteen keys only: `app_name`, `logo_url`, `brand_colors`, `locales`, `default_locale`, `signatory_name`, `signatory_title`, `timezone`, `ui.document_layout_default`, `notifications.email_copy`, `module_upgrade.window`, and two outbound-send caps. An unknown key is refused. **No `country`, no `jurisdiction`.** | `lib/letflow/identity/tenant_settings.ex` (moduledoc "Allowed keys", `@allowed_keys`) |
| Tenant time zone | IANA name checked against PostgreSQL; default `Asia/Almaty` (marked "assumption, owner may change"). | `lib/letflow/identity/tenant_timezone.ex` (`@default`), `lib/letflow/identity/tenant.ex` (`timezone` validation) |
| Default language | `locales` and `default_locale` per tenant, shape `ru`, `kk`, `en-US`. | `lib/letflow/identity/tenant.ex` (`@locale_regex`) |
| Currency | Platform list of currencies; each tenant switches them on or off and marks one as the tenant currency; without a row it is **KZT**. | `lib/letflow/currencies.ex`, `lib/letflow/currencies/catalog.ex`, `docs/design/currency-directory.md` |
| Document numbering | A document type declares `numbering_scope` (`:year` or `:none`), `number_prefix`, `number_pad`; the number is taken under a row lock; label `PREFIX-<year>-000123`. A cancelled version "is never issued again" and its number is **not** given back. | `lib/letflow/documents.ex` (`number_of!`, `allocate_number!`, `number_label`, `cancel/3` doc), `lib/letflow/documents/document_type.ex` |
| Numbering year | Hard-coded: "the calendar year at UTC+5 (Asia/Almaty)". Not read from the tenant time zone. | `lib/letflow/documents.ex` (doc of `issue/2`, "The period year is the calendar year at UTC+5") |
| Entity number series | A separate per-entity-type series: prefix, padding, period `year` or `none`; definitions are insert-only (no edit, no delete). | `lib/letflow/number_sequences.ex` (`period_for`, `format`), `lib/letflow/number_sequences/definition.ex` |
| Work-order numbering | `<prefix>-<year>-<6 digits>`, year taken in UTC. A second, different year rule in the same product. | `lib/letflow/modules/mes_core/work_orders.ex` (moduledoc) |
| Print forms (layout as data) | A form is a JSON layout in `priv/print_forms/` plus a message catalog `messages.json` with `ru` and `kk` text per key and a `kk_status`. All shipped forms are Kazakh official forms (annex of a Ministry of Finance order, forms DA-1 to DA-4, Inv-8, Inv-10, Inv-18, Z-1, Z-2). Currency words in the forms say "теңге". | `lib/letflow/documents/form_print.ex`, `priv/print_forms/*.json`, `priv/print_forms/messages.json` |
| Print forms (tenant template) | A tenant can upload its own docx template per `(form, locale)`; draft, active, retired, rollback; the print path fails closed if the template no longer validates. | `lib/letflow/documents/official_form_templates.ex`, `lib/letflow/documents/form_template.ex` |
| Print override | Per-tenant layout override of a document type; the draft's `locale` (`ru` or `kk`, else default) selects the row. Only `ru` and `kk` are recognised. | `lib/letflow/documents.ex` (doc of `issue/2`), `lib/letflow/documents/print_overrides.ex` |
| Rounding | No central rule. A form field prints with a fixed number of decimals (`Decimal.round(decimals)`, default rounding of the library); the ledger rounds quantities to 9 decimals; a count result rounds down to a whole number. | `lib/letflow/documents/form_print.ex` (decimals clause), `lib/letflow/ledger/validate.ex`, `lib/letflow/modules/assets/count_result.ex` |
| Calendars | None. Only calendar-month partition maintenance of the event store and a fixed-length "Y = 365 d" convention for timers. **No holiday list, no working-day calendar, no day-transfer list.** | `lib/letflow/definitions/graph.ex` (fixed-length calendar comment), `lib/letflow/event_store/partition_maintenance.ex` |
| Code tables / catalogs | Tenant-defined master data lives in entity types (any tenant can add a table of codes) and is read by scripts only through a "readable masters" list. `modules/codes` is **barcodes**, not code tables. | `lib/letflow/scripts/policy.ex` (readable masters), `lib/letflow/modules/codes/codes.ex` |
| Per-tenant switches | Four-eyes approval switch per tenant, negative-balance switch per registration, module install and upgrade window per tenant. These are the pattern for "a rule is a tenant setting". | `lib/letflow/approval_rules.ex`, `lib/letflow/ledger_settings.ex`, `lib/letflow/modules/installs.ex` |
| Packs | A solution pack exports and installs several definitions at once; a tenant config bundle exports and imports tenant settings. These are the carriers a country pack would ride on. | `lib/letflow/definitions/solution_pack.ex`, `lib/letflow/tenant_config_bundle.ex` |
| Tenant scripts | Sandboxed scripts per tenant with a kill switch, readable-master list, a two-person publish rule (`strict` or `solo_audited`). | `lib/letflow/scripts.ex`, `lib/letflow/scripts/policy.ex` |
| Web language | The SPA carries ru, kk, en catalogs per module. | `web/src/i18n/` |
| HR already written (docs only) | HR specification pages, first-slice proposal H1 to H6 and the design checks P-1 to P-3. | `docs/bp/hr/first-slice.md`, `docs/bp/hr/README.md` |

**Reading of the table.** Everything is "KZ unless the tenant says otherwise", and the tenant can say otherwise only
for time zone, language, currency and templates. The country is nowhere stored, so no rule can depend on it today.
Three places already hard-code a KZ choice: the numbering year (UTC+5), the currency default (KZT) and the shipped
print forms.

## 2. Options (STEP 2)

### 2.1 Options in one table

| | **A. Country pack of DATA** | **B. Per-country IMPLEMENTATION of a named rule** | **C. Tenant-written scripts** |
|---|---|---|---|
| **What it is** | A bundle (settings, code tables, holiday calendar, number series, print forms and legends, rounding choice, language) installed in the tenant when it picks a country. The rule is the same for all; only its parameters differ. | The core names a rule with a fixed input and output (for example "leave days for a period"). Each country has its own implementation module; the tenant country picks which one runs (an Elixir behaviour, one module per country). | The tenant (or the vendor on its behalf) writes the rule as a sandboxed script and attaches it to the step. |
| **What the owner sees** | A "Country" choice at tenant setup, then every value of the pack as a normal, editable setting or table in the admin screens. Readable, changeable by the tenant admin. | The same "Country" choice. The rule itself is not visible; the owner sees its *result* and a description page per country. Changing the rule needs a release. | A script editor and a publish step. The rule is visible to those who read code; for a business owner it is opaque. |
| **What changes in the core** | A tenant `country` setting (a new key in the closed list); a working-calendar table; the numbering year read from the tenant time zone; pack install and a way to reset a value to the pack default. | Everything of A, plus: a behaviour per named rule, a registry that maps `(rule, country)` to a module, a fallback, a contract test every implementation must pass, a rule per extension point in the core steps. | A hook in the step that calls a script; readable-masters list; the script must be allowed to read the calendar and the settings. Mostly exists (scripts, policy), but no step uses it for legal rules. |
| **Who writes it** | Business analyst and a local expert; no developer for a new value. A developer only for a new *kind* of table. | A developer, reviewed; the BA writes the description and test cases; a local expert confirms the law. | The tenant's own person or a consultant. No platform review of the legal content. |
| **Tests** | Data checks (the pack loads, values are in range, the form prints); a golden-file test per form. | One shared contract test for the behaviour plus a fixed table of cases per country (inputs and expected outputs). Heaviest. | Tenant's own responsibility; the platform tests only the sandbox. |
| **Risk** | Low. The risk is a wrong value (a law changes): fix by editing data, no release. Cannot do a different algorithm: the owner will hit the wall at the first real case. | Medium. Code in the core for law that changes; a bug is in every tenant of that country at once (also a benefit: one fix). Risk of "if country == X" spreading outside the behaviour. | High for legal rules: two tenants of one country can differ; the platform cannot say which one is right; a law change needs every script edited; a script bug is a payroll or compliance bug. |
| **A new country costs** | A pack: weeks of BA and expert work, **no developer** unless a new kind of table. | A pack **plus** one implementation per rule that differs: a developer for each, plus the contract test cases. | Nothing for the platform; everything for the tenant, repeated per tenant. |
| **Fits D-253** | Yes: the customization is in the tenant, the core only carries the extension points. | Yes, flagged: the deviation lives in the core because the algorithm differs; the customization point is the behaviour. | Yes in form, but weak: the core has no say on correctness. |
| **Best for** | Days per year, holiday list, codes, series, forms, legend, language, currency, rounding *mode*. | An algorithm that differs in shape: a different formula for leave length, a different order of checks. | A one-off rule of one company that is not law. |

Sources of the approach: pattern "Strategy" (E. Gamma, R. Helm, R. Johnson, J. Vlissides, *Design Patterns*, 1994,
the chapter on Strategy; edition and page UNVERIFIED) and "Plugin" / "Separated Interface" (M. Fowler, *Patterns of
Enterprise Application Architecture*, 2002, chapter 18; page UNVERIFIED); country codes by ISO 3166-1 (clause of the
alpha-2 list; UNVERIFIED); locale data by the Unicode CLDR project (current release number UNVERIFIED). I could not
open these books or standards in this session, so no clause number is given.

### 2.2 Recommendation

1. **Make the country a tenant setting** (`country`, an ISO 3166-1 alpha-2 code; default `KZ`, so every existing tenant
   reads exactly what it reads today). This is the one new core key. Reason: nothing else can select a pack or a rule.
2. **Option A is the base.** A country pack is data: settings, tables, calendars, codes, series, forms and legends,
   rounding choice. The tenant admin may edit any value; the pack gives the starting point ("modern good practice as
   the default, the installation adapts it", D-251).
3. **Option B only where a pack cannot express the rule**, and each such rule is a small named behaviour with a
   written contract (inputs, outputs, cases per country). Start with **none** and add one the first time an
   analyst proves in writing that a parameter cannot express the difference. The core names the *rule*, never a
   country: the registry maps the country to an implementation, and a missing implementation falls back to the
   KZ one with a visible notice. This keeps "if country == UA" out of the product.
4. **Option C is not used for legal rules.** It stays for a company's own business rules (its own thresholds, its
   own routes), which is what it is built for. A country's legal rule must be the same for every tenant of that
   country, so it cannot depend on who wrote a script.
5. **Where option B is chosen, the owner is told** (D-253): the page of the rule names the reason (the algorithm
   differs), the options (a parameter, a behaviour, or a core change) and asks for a decision before building.

Why this order: it matches the owner's own preference (customization in the tenant), keeps the first build small
(one setting and some tables), and does not close the door on B (the setting is what B would also read).

## 3. What HR needs NOW: KZ only (STEP 3)

HR is a normal tenant module, installable in any tenant (D-262 answer 1), first slice H1 to H4 (D-265). The tenant
named in D-265 is a KZ company, so **no second country is built now**. The aim is to make the six KZ items below
*parameters of the tenant* so a UA tenant can be added later without touching the module.

### 3.1 Data or rule, item by item

| HR item (source) | Data or rule | Where it lives | Today in the platform |
|---|---|---|---|
| **Days of leave per year** (wife's answer В5: a tenant setting; KZ: calendar days, not less than 21; "better to check by the labour code"; PM recalls 24) | **Data** (one number per leave type plus a minimum) and a **check** (the value may not be set below the legal minimum of the country pack). | Pack value `leave.days_per_year`, `leave.minimum`, the unit `calendar days`; the tenant may raise, not lower. | No setting for it. A tenant setting key must be added (closed list). |
| **The holiday and working-day calendar** | **Data**: a table per year of public holidays and moved working days, entered by an administrator (the Government publishes the moved days each year; UNVERIFIED). | Pack table `calendar`, rows: date, kind (holiday, moved working day, short day). | **Does not exist** (section 1, "Calendars"). A new core table. |
| **Hours rounding** (В7: round to hours; other tenants may differ) | **A small rule with a parameter**: mode (up, down, nearest) and step (1 hour). Same algorithm, two numbers. Stays option A. | Pack setting `time.round_mode`, `time.round_step`. | No central rounding; each form fixes its own decimals. A shared rounding helper is needed. |
| **The timesheet form** (В4: the KZ form; codes) | **Data**: the print layout and the code table (a letter code per time type). The form is in the folder of examples; the BA checks the text of the official form before it is shipped. | `priv/print_forms/` layout plus `messages.json` entries with `ru` and `kk`; a code table of time types. | The mechanism exists (section 1, print forms); the HR form does not. |
| **Order numbering rules** (D-262 answer 4; В2) | **Mostly data**: prefix, suffix, padding, "restart each year" or "from company creation" (the Л/С series), and an editable start value (last used Л/С number is 20: example from the decision). **One rule differs from the platform:** a cancelled order **returns its number** (В2). | Number series per order type in the pack. | Prefix, padding and year or none exist. Editable counter: design check P-3 (`docs/bp/hr/first-slice.md`). **Return of a cancelled number does not exist** and contradicts section 1 (`cancel/3`: "never issued again"). |
| **The print legend** (В6: the codes are enough, print a legend) | **Data**: a list of code and meaning, in `ru` and `kk`, printed under the form. | `messages.json` entries of the form. | Mechanism exists. |

**Summary: five data items, one small parameterised rule (hours rounding), one genuine rule change (the number of a
cancelled order is returned).** None needs a per-country algorithm yet.

### 3.2 What each KZ item looks like for a later UA tenant (for the test of the design, not built)

| Item | KZ (this tenant) | A UA tenant would change |
|---|---|---|
| Leave days | calendar days, minimum from the pack | the unit and the minimum (values only: **data**) |
| Calendar | KZ holidays and moved days | another list (**data**) |
| Rounding | whole hours | possibly another step (**data**) |
| Timesheet form and codes | KZ form | another form and codes (**data**, a print layout) |
| Order numbering | series П, К, Л/С with the rules above | another series list (**data**); the "return the number" rule would be a **setting** of the series, not a country test |
| Legend | `ru`, `kk` | `uk` language: the print override only knows `ru` and `kk` (section 1), so a **core change** to accept more locales |
| Leave **calculation** when a leave spans a holiday | a holiday inside a leave is counted by the pack rule | **a real algorithm difference is plausible here**: this is the first candidate for option B, to be proven by a written case, not assumed. UNVERIFIED: I did not open the UA labour law. |

### 3.3 What must change in the CORE (flagged per D-253)

Each item is not forbidden and not done silently; the reason and the options are named, and the owner decides.

| # | Change | Why it cannot live in the tenant | Options | My pick |
|---|---|---|---|---|
| C1 | **Tenant `country` setting** | The closed settings list is code; a tenant cannot add a key. | (a) a core key; (b) store it in a tenant table of an HR module only. | (a): other modules will need it too. |
| C2 | **Return the number of a cancelled order** (В2) | Numbering is a core service. Today the number is consumed for good ("gap-free", a cancelled version "is never issued again"). The wife wants the number back. A later order may already carry a higher number: the PM flagged this case. | (a) a per-document-type setting "cancel returns the number", honoured only when the cancelled number is the **last** one issued in its series and period; otherwise the number stays used and the order is cancelled by a cancelling order; (b) never return (the platform rule today); (c) allow a gap and a re-issue of any free number. | (a): it matches the platform rule (no duplicates, no silent gaps in the middle) and the wife's case in the common situation. The audit keeps both facts. This reverses the earlier PM assumption, so the owner confirms. |
| C3 | **Numbering year from the tenant time zone** | The year is fixed at UTC+5 in the core; a tenant outside that zone gets the wrong year at the new year. For HR numbering "restarts each year" this is a real bug on 31 December. | (a) read the tenant zone; (b) keep UTC+5 and tell the tenant. | (a). |
| C4 | **A working calendar table** (holidays, moved days) and a reader | No such table exists; every module would invent its own. | (a) one core table, read by modules; (b) HR-only table. | (a), as it feeds timers, timesheets and due dates. |
| C5 | **A shared rounding helper with mode and step** | Each form fixes its decimals; the timesheet needs a tenant choice. | (a) a core helper; (b) rounding inside HR. | (a), small. |
| C6 | **A country pack carrier**: install a pack at tenant setup, a "reset to pack default" action | A pack is more than a definition pack today; the tenant config bundle covers settings only. | (a) extend the config bundle and solution pack; (b) a new pack type. | (a): both already exist (`tenant_config_bundle.ex`, `solution_pack.ex`). |
| C7 | **More than `ru` and `kk` on print** (only for a later UA tenant) | The print override and form catalog know two languages. | add `uk` and `en` to the catalog and override resolution. | Later, not for HR now. |

Existing tenants stay as they are: `country` defaults to `KZ`, so C1 to C6 change nothing for a tenant that does not
choose. C2 and C3 change behaviour for a tenant that uses them, so each is behind a setting or a version of the
document type; a migration plan is part of the build task, not of this page.

## 4. What this page does not do

- It writes no code and no requirement; it queues no task (D-261, D-253).
- It does not decide any law. The numbers marked UNVERIFIED (24 days; moved working days published each year; the UA
  rules) must be checked in the text of the law by a local expert before they enter a pack.
- It does not create the HR tenant (D-265: the new tenant is made only when H1 is ready).

## 5. Open questions (for the owner)

| # | Question | My recommendation |
|---|---|---|
| Q1 | Do you accept the order **A first, B only on proof, C never for legal rules** (section 2.2)? | Yes. |
| Q2 | Is **country** a core tenant setting for all modules (C1), default `KZ`? | Yes. |
| Q3 | A cancelled order returns its number (В2): accept option (a) of C2: only when it is the last number of its series and period, otherwise the number stays used? | Yes; confirm with the wife what she expects in the other case. |
| Q4 | May a tenant **lower** the legal minimum of leave days (for example set 20 when the pack says 21)? | No: the pack minimum is a check; the tenant may raise. |
| Q5 | Days per year: the wife says "not less than 21", the PM recalls 24 for Art. 88 of the Labour Code of 23 Nov 2015. Which value does the KZ pack carry? | The BA checks the law text (I could not open it); ask the wife for the number her company applies. |
| Q6 | Who keeps the holiday and moved-day calendar up to date each year: the tenant admin, or the platform pack release? | The tenant admin edits; the pack release brings a proposed list each year. |
| Q7 | Do you want me to prepare the first test of option B on the UA leave-over-holiday case now, or only when a UA tenant exists? | Only when a UA tenant exists (you said KZ only now). |

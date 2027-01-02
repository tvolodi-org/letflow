# Item audit L-07 — Print templates and per-tenant overrides

Written 2027-01-02 (task T-5697). **The product's trunk was read at product commit `336841128`**
(2027-01-02, "feat(web): REQ-970 slice E of the assets, maintenance and procurement pickers"),
through `origin/main` of the product checkout; every file named below was read at that revision
and no other. **No click was made in the QA app**: the QA statements below are about code that
`main` auto-deploys, not about a walk of the screens. Nothing in the product was changed by this
audit (no code, no requirement status, no item status).

**The item.** L-07 "Print templates and per-tenant overrides"; its outcome on the dashboard is
**"A tenant can adapt printed documents"**; the dashboard status is `designed`.

**Two different mechanisms answer that one outcome, and only one of them reaches a printed
document.** They are easy to confuse, because the dashboard title names the first and the screens
sit next to each other:

| Family | What the tenant owns | Decision | Where it stands |
|---|---|---|---|
| **A — the layout override** | a JSON print layout per document type and language (`ru`, `kk`, `default`) | `docs/migration/decisions/0068-per-tenant-print-template-overrides.md` | storage, API, screen, issue-time pinning: built and merged. **No print in the product reads it.** |
| **B — the company template of an official form** | its own Word file of a shipped official form, per language | `docs/migration/decisions/0089-official-form-company-templates.md` | storage, API, screen, editor, print: built. **The `.docx` print uses the tenant's file; the PDF does not** (the converter is off). |

The screen named in the item title ("Print Templates") is family A. The thing that actually
changes a printed document today is family B.

## 1. The parts of the outcome, and what is built

| # | Part of "a tenant can adapt printed documents" | State | Evidence on the trunk |
|---|---|---|---|
| 1 | The tenant can keep **its own version** of a printed document's layout, per tenant and per language, with a lifecycle (draft → active → retired), versions, an audit trail and no cross-tenant access | **built** (both families) | family A: the table `document_print_overrides` (`priv/repo/migrations/20261027200001_create_document_print_overrides.exs`), the schema `lib/letflow/documents/print_override.ex`, the context `lib/letflow/documents/print_overrides.ex::save_draft` and `lib/letflow/documents/print_overrides.ex::activate` (REQ-579, `docs/requirements.yaml`); family B: `priv/repo/migrations/20261115300001_create_official_form_templates.exs`, `lib/letflow/documents/official_form_templates.ex::upload`, `lib/letflow/documents/official_form_templates.ex::activate` |
| 2 | The tenant can **author and change** that version from the UI | **built** (both families) | family A: `web/src/pages/admin/PrintTemplatesPage.tsx::PrintTemplatesPage` with the editor `web/src/components/admin/PrintLayoutEditor.tsx::PrintLayoutEditor` and the API client `web/src/api/documentPrintOverrides.ts::documentPrintOverridesApi` (REQ-614); the route `web/src/router.tsx` and the nav entry `web/src/components/layout/AppShell.tsx` (en/ru/kk); family B: `web/src/pages/admin/official-forms/OfficialFormTemplatesPage.tsx::OfficialFormTemplatesPage` with the copy dialog, the edit steps and the field picker (REQ-919) |
| 3 | The tenant can **see** what its version looks like before it is used | **built**, with synthetic content only | family A: `web/src/components/admin/PrintLayoutPreview.tsx::PrintLayoutPreview` draws the blocks with placeholders (`[entity_type.field_name]`), never a stored value; family B: the route `GET /documents/official-form-templates/:id/preview` of `lib/letflow/routers/documents.ex` fills the template with sample data. No preview of a real issued document exists in either family |
| 4 | The tenant's version **replaces the platform's version when the document is printed** | **family B: built** for the `.docx` (the tenant's file is filled instead of the shipped one). **family A: NOT built** | family B: `lib/letflow/documents/form_print.ex::build_marked` calls `lib/letflow/documents/official_form_templates.ex::print_docx` with the tenant's schema, and the print route of `lib/letflow/modules/stock/router.ex` (`GET /documents/:id/print`) and of `lib/letflow/modules/assets/router.ex` pass it. family A: the only reader of a stored override outside the management context is `lib/letflow/documents/override_render.ex::render`, which is called by `lib/letflow/documents.ex::attach_artefact` — and **nothing in `lib/` calls `attach_artefact`, and no route renders an issued document**. The fallback it would use does not exist either: the renderer registry `lib/letflow/documents/renderers.ex::fetch` is empty (`@renderers []`), and no shipped document type names a `template_ref` (only `lib/letflow/documents.ex::register_type` ever reads one). The module print routes never read the table: `git grep -n "document_print_overrides" origin/main -- lib` prints only the schema, the context and the migration. The product's own decision record says the same in its own words (decision 0089, D9): "The Print-templates part of row D7 (overrides do not reach module prints) stays true" |
| 5 | The tenant's version shows **the document's fields** | **family B: built** (the field picker lists the names a form may carry and the print fills them with the real values). **family A: NOT built** | every shipped document type registers `declared_fields: %{}`: `lib/letflow/modules/stock/stock.ex::document_types`, `lib/letflow/modules/assets/assets.ex::document_types`, and the same in `lib/letflow/modules/maintenance/maintenance.ex` and `lib/letflow/modules/procurement/procurement.ex`. A layout may name only a declared field (`lib/letflow/documents/print_layout.ex::validate`), so a layout of a shipped type can hold literal text and spacers and **no field and no table column at all**. The official-form picker likewise does not offer the tenant's logo (REQ-919: "tenant.logo is not offered") |
| 6 | The tenant **starts from the platform's default** and finds what it may adapt | **family B: built** (`POST /documents/official-form-templates/defaults/:form/copy` → `lib/letflow/documents/official_form_templates.ex::copy_default`, plus the field picker). **family A: NOT built** | no route of `lib/letflow/routers/documents.ex` lists document types or their declared fields (the router holds only `PUT /types/:key/retention` beside the override routes), so `web/src/components/admin/PrintLayoutEditor.tsx::PrintLayoutEditor` asks for a **hand-typed type key** and starts from an empty layout (`{"layout_schema_version": 1, "blocks": []}`) |
| 7 | The tenant's version prints as **PDF** | **NOT built** (the `.docx` prints; the PDF of the tenant's own file is refused) | the Word-to-PDF converter is **off by default**: `lib/letflow/documents/pdf_converter.ex::enabled?` reads a platform setting whose default is `enabled: false`, and `deploy/.env.example` leaves `LETFLOW_PDF_CONVERTER_ENABLED` empty. A PDF of a company copy is then refused with `pdf_own_template` (the route tables of `lib/letflow/modules/stock/router.ex` and `lib/letflow/modules/assets/router.ex` name the code). This is a settled decision, not an accident: decision 0089 D6 puts the PDF of a company copy into slice S6, "with its own decision record, its own security review and the owner's call", and D6's amendment of 27 Dec 2026 refuses the PDF rather than printing a PDF with the platform text beside a Word file with the company's text |
| 8 | **One administrator is enough** to adapt (owner checklist item 10, "no step requires a second person without a switch") | **family B: built** (one administrator may activate; the audit records `self_activated`). **family A: NOT built** | `lib/letflow/documents/print_overrides.ex::activate` refuses the creator of the draft with `{:conflict, :needs_second_admin}` and a database `CHECK (activated_by <> created_by)` refuses it too; there is no setting that lifts the rule. The screen shows the refusal (`web/src/pages/admin/PrintTemplatesPage.tsx::PrintTemplatesPage` and the UAT scenario `test/fixtures/uat/scenarios/tenant-administration/tenant-admin-56-print-templates-screen-author-preview-and-save.yaml`, step 15) |
| 9 | The tenant's **logo** is on the printed document | **NOT built** | decision 0068 D1 names the logo among what an override changes, but the layout has no image block (`lib/letflow/documents/print_layout.ex`: "There is no image block and no key that carries a link, script or expression"), and the field picker of the official forms does not offer the tenant's logo (REQ-919). A tenant can put its logo into its **own** Word file by hand; the platform's own layouts have no place for one |
| 10 | The **official wording** of the forms (Russian and Kazakh) is settled and is the platform's or the tenant's | **NOT built — blocked on the owner** | decision 0068 D6 and its slice S5 are blocked on the open question Q1 (who owns and signs off the official RU/KK wording); the record says "No official wording ships before the owner answers". The wording the platform ships today is a machine draft: "Not an official form: the Russian and Kazakh wording is a machine draft for the native check (UAT)" (`lib/letflow/modules/stock/document_print.ex`) |

### What the parts say together

Parts 1, 2, 3, 4, 5, 6 and 8 (family B) are built and merged; the dashboard status `designed` is
stale for them. Part 4 is the one that decides the item: **in family A the tenant's adaptation
is stored, versioned, audited, pinned onto the issued document at issue and then never used** —
the render path (`lib/letflow/documents.ex::attach_artefact` →
`lib/letflow/documents/override_render.ex::render`) has no caller and no route, the fallback
registry is empty, and no module print route reads the table. Part 5 makes it worse: even if a
renderer were registered, the shipped document types declare no fields, so a tenant's layout has
nothing to print.

## 2. The true status

**`building`.**

Not `designed`: the storage, the API, the permission, the audit trail, the screen and the
issue-time pinning of family A are merged and deployed (REQ-571, REQ-579, REQ-614, REQ-624, all
`status: done` in `docs/requirements.yaml`), and family B is merged further still (REQ-919,
REQ-943, REQ-944). The dashboard understates the work.

Not `on_qa`: a user can open the Print Templates screen on QA (the screen, the nav entry and the
five routes are on `main`, which auto-deploys) and can save a draft — but the adapted document
never reaches a printed paper, so the outcome of the item is not usable on QA. The one adaptation
that does reach a paper today is the company's own Word file of an official form, and it prints
as `.docx` only, because the Word-to-PDF converter is off by default. No UAT run of the
print-template scenarios (`tenant-admin-56`, `tenant-admin-57`, `tenant-admin-59`) is recorded in
the team's run history, and the browser scenario of the company-template flow
(`test/uat/browser/BP-PLATFORM-41-official-forms-own-template-ui.json`) is a spec, not a walk to
cite.

Not `accepted` and not `in_production`: the outcome is not achieved, and the product is not in
production for this tenant area at all.

## 3. The NOT built parts, one buildable slice each

Each slice below is one NOT built part of the outcome. A slice that needs a decision only the
owner can make, a new grant, a real key or money is marked **needs the owner** instead of
buildable — those are not in the "Left over" list at the end.

### Slice 1 — The tenant's layout override reaches the printed document

*Part 4 (family A).*

Title: `feat(documents): the tenant's print-layout override is rendered by the print route of an issued document`

Acceptance criteria:

1. The print route of an issued document (`GET /documents/:id/print` of the stock module and of
   the assets module — the two families that print an issued version of a document) resolves the
   tenant's **active** layout override for the document's type and language in the same order as
   the issue does (`lib/letflow/documents.ex::issue`: the language of the document, else
   `default`, else none) and renders the paper with it through
   `lib/letflow/documents/print_layout.ex::render`; the platform layout is used when the tenant
   has no active override (for the plain act of the stock module that platform layout is the
   code-built layout of `lib/letflow/modules/stock/document_print.ex::build`), and the answer
   says which layout was used (the two headers of REQ-943, `x-letflow-template-layout` and
   `x-letflow-own-template`). The other print families (the HR orders, the count paperwork) are
   named in the task text of the follow-up, not here.
2. A second tenant's active override never applies: a print in tenant B of a document of the same
   type and language gives the platform layout and the header says so (the C3-render test of
   decision 0068 D3, on the print route this time).
3. A layout that no longer validates (a field the tenant restricted after the override was
   activated) refuses the print and does **not** fall back silently to the platform layout
   (decision 0068 D3, "fail closed, no fallback").
4. The tenant's own language is honoured: an override of the language `ru` changes the Russian
   paper, one of `kk` the Kazakh paper, one of `default` both.
5. A test names the changed source files (`lib/letflow/documents/override_render.ex`,
   `lib/letflow/modules/stock/router.ex` and the module print source it reads).

What it needs: the module print path of one module (start with the stock plain act), the
resolution helper of `lib/letflow/documents/print_overrides.ex` reused as it is, and no new
permission (the print route already has its read permission). It is the slice that makes the
item's own screen worth anything; **slice 2 is its prerequisite** for any layout that shows a
field.

### Slice 2 — The shipped document types declare their fields

*Part 5 (family A).*

Title: `feat(modules): the shipped document types declare their fields, so a tenant's layout can name them`

Acceptance criteria:

1. The document types of the stock and the assets modules register their `declared_fields`
   (the entity type and the field names of the issued content they carry) instead of `%{}`
   (`lib/letflow/modules/stock/stock.ex::document_types`,
   `lib/letflow/modules/assets/assets.ex::document_types`).
2. A layout that names one of those fields is accepted by
   `lib/letflow/documents/print_layout.ex::validate` and is rendered with the value of the
   issued version; a layout that names a field outside the declaration is still refused.
3. A field the tenant restricted (`entity_field_restrictions`) is refused in a layout as before,
   and the refusal carries the rule and the path only, never a value (decision 0068 D5).
4. The change keeps the type registration frozen: a type that already has documents is not
   re-registered with a different set of fields (`lib/letflow/documents.ex::register_type`
   refuses a changed registration with `document_type_frozen`), so the migration path of the
   existing rows is stated in the task text.

What it needs: the field list of each issued document type, which the module already holds in
its print source (`lib/letflow/modules/stock/document_print_source.ex`,
   `lib/letflow/modules/assets/document_print_source.ex`). No owner decision, no new grant.

### Slice 3 — The Print Templates screen names the type, its fields and the platform default

*Part 6 (family A).*

Title: `feat(web): the Print Templates screen picks the document type, offers its fields and starts from the platform layout`

Acceptance criteria:

1. A new route of `lib/letflow/routers/documents.ex` lists the document types of the tenant with
   their declared fields and the platform layout of each, under the permission of the screen
   (`:DocumentPrintTemplatesManage`); the screen reads it and the type key is **chosen**, not
   typed.
2. The editor offers the fields of the chosen type (as the official-form screen already does
   with its field picker, REQ-919) and the layout is written from the choice, not from JSON the
   administrator has to know.
3. The editor can load the platform layout of the chosen type as the starting point of a new
   draft, and the preview shows it.
4. The screen keeps its en/ru/kk texts, and the strings it adds are in all three languages
   (`web/src/pages/admin/printTemplatesMessages.ts`).

What it needs: slice 2 (the fields of the types) for the field list; the platform layout per
type, which is the code-built layout of the print source of the module.

### Slice 4 — One administrator may activate a layout override

*Part 8 (family A).*

Title: `feat(documents): a tenant setting lets one administrator activate a print-layout override`

Acceptance criteria:

1. A tenant setting (default: the current rule) decides whether the creator of a draft may
   activate it; with the setting on, the activation succeeds and the audit entry records
   `self_activated` as the official-form path already does
   (`lib/letflow/documents/official_form_templates.ex::activate`).
2. With the setting off, the refusal is unchanged (`needs_second_admin`) and the screen still
   shows it.
3. The check `activated_by <> created_by` of the database is changed together with the code, and
   the tenants that already have rows keep working.

What it needs: a tenant setting of the same kind the official-form path follows. The owner
checklist item 10 asks for a switch, so the default may stay as it is.

### Slice 5 — A logo on the printed document

*Part 9.*

Title: `feat(documents): a layout can carry the tenant's logo, and the standard layouts offer the logo field`

Acceptance criteria:

1. The layout gains a bounded `image` block that names the tenant's logo (the tenant byte store
   behind the tenant logo route), with the size and content-type limits the byte store already
   applies; the renderer either draws it or refuses it with a rule and a path, never with a
   silent blank.
2. The official-form field picker offers the logo field (REQ-919 leaves it out today), so the
   tenant's own Word file can carry it and the standard layout has a place for it.
3. A layout that names a logo the tenant has not uploaded is refused at save and at activation.

What it needs: the tenant byte store of the logo (it exists: the tenant logo route of
`lib/letflow/plugs/api_pipeline.ex`) and the image path of the hand-written PDF writer
(`lib/letflow/documents/print_layout/pdf.ex`), which today draws text and vector shapes only.

### Needs the owner

**Slice 6 — The tenant's own Word template prints as PDF.** *Part 7.* Decision 0089 D6 puts this
in slice S6, "with its own decision record, its own security review and the owner's call", and
D6's slice list says: "S6 (PDF from the company docx) waits for the owner". The Word-to-PDF
converter is a separate service that the platform configuration reaches
(`lib/letflow/documents/pdf_converter.ex::enabled?`); it is off by default and
`deploy/.env.example` leaves its variables empty. Turning it on is a deployment and an
infrastructure decision (the service, its capacity and its running cost), not a code change in
this repository. The owner decides whether QA and the production tenant get the converter, and
the change that follows is the environment and the decision record, not a slice of this
repository.

**Slice 7 — The official wording of the forms.** *Part 10.* Decision 0068 D6 leaves it to the
owner: who owns and signs off the official Russian and Kazakh wording, and which form applies to
which transaction (Q1; the options are named in the record, the recommendation is A, the tenant
authors every official layout and the platform ships no official wording). Until that answer
exists, the wording the platform ships stays a machine draft and the team must not author it.

## 4. What was not checked

- No QA click was made: the statements about QA are about code that `main` auto-deploys.
- The legal wording of the forms was not judged; it is the owner's (slice 7).
- The size of the picture produced by the tenant's own Word file was not measured.
- The official forms print in Russian and Kazakh only (the route tables name `lang=ru|kk`); the
  English official form is not part of the outcome and was not audited.

## Left over:

- Left over: slice 1 — the tenant's print-layout override is rendered by the print route of an issued document (task to be queued).
- Left over: slice 2 — the shipped document types declare their fields, so a tenant's layout can name them (task to be queued).
- Left over: slice 3 — the Print Templates screen picks the document type, offers its fields and starts from the platform layout (task to be queued).
- Left over: slice 4 — a tenant setting lets one administrator activate a print-layout override (task to be queued).
- Left over: slice 5 — a layout can carry the tenant's logo, and the standard layouts offer the logo field (task to be queued).

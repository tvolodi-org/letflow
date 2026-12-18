# Master data: customization audit (follow-up of docs/bp/master-practice.md, T-3988)

Docs only (D-194). Rule D-251/D-252: the CORE is the functionality as in the books; tenant customization is the PREFERRED
way, not absolute. Code is read on origin/main (`git show origin/main:<path>`), cited `file:line`. The process list is
`docs/bp/master.json` (BP-MASTER-01..19); `master.md` is generated and not edited. This file deepens the table "CORE / TENANT
CUSTOMIZATION per process" of `master-practice.md`; it changes no status.

## Sources (none opened in this step)

| # | Source | Used for | Check |
|---|---|---|---|
| S1 | DAMA-DMBOK2 (DAMA International, 2nd ed., 2017), chapter "Reference and Master Data Management" | master data is governed by a steward; code lists and hierarchies are configured per organisation | UNVERIFIED (no chapter or page claimed) |
| S2 | ISO 8000 series (data quality), master data part | a data format is agreed per data owner and checked | UNVERIFIED (part number not confirmed, none cited) |
| S3 | GS1 General Specifications (GS1, current release) | identifier keys and their check digit; label symbology chosen per use | UNVERIFIED (no clause numbers) |
| S4 | Common ERP practice (item master: units with conversion, item types, tracking by lot or serial; number ranges per tenant) | what an item, unit and code master carries | practice, not a standard |

Every "the books treat X as configurable" below rests on S1/S2/S4 and is UNVERIFIED until the owner opens them.

## 1. What a tenant can change today (all six modules)

Common facts. No master module has a settings screen: `settings_schema: nil` in `lib/letflow/modules/org/org.ex`, `lib/letflow/modules/catalog_items/catalog_items.ex`,
`lib/letflow/modules/codes/codes.ex` (locations: manifest at `lib/letflow/modules/locations/locations.ex`, same shape, `settings_schema` line not re-read, UNVERIFIED).
Master record types are module-managed: the generic entity routes answer 403 `entity_type_managed` after install
(`lib/letflow/modules/catalog_items/catalog_items.ex`, `lib/letflow/modules/codes/codes.ex`), so a tenant cannot add a field to them through the generic entity
editor (the field list is the pack's `priv/modules/<module>/entity_definitions/*.json`, e.g. `catalog_item.json`). Roles are a closed
set; a module cannot create one (`docs/roles.md`). Write permissions: `OrgStructureWrite`, `OrgEmployeesWrite` (`lib/letflow/modules/org/org.ex`),
`CatalogLotsWrite` (`lib/letflow/modules/catalog_items/catalog_items.ex`, no role grants, TENANT_ADMIN holds it: `lib/letflow/modules/catalog_items/catalog_items.ex`),
`CodesWrite`/`CodesRead` (`lib/letflow/modules/codes/codes.ex`), `LocationsWrite` (`lib/letflow/modules/locations/locations.ex`). TENANT_ADMIN holds every
tenant-scope permission (`docs/roles.md`).

| Process | Customization point today | Where (file:line) | Who may change it | What it cannot change |
|---|---|---|---|---|
| 01 legal entities, sites | its own entities and sites (data); free name, address | routes `lib/letflow/modules/org/org.ex` | `OrgStructureWrite` | BIN format: exactly 12 ASCII digits, `lib/letflow/modules/org/masters.ex`; unique among live entities, `bin_taken` (`lib/letflow/modules/org/masters.ex`); the country rule is decision D-065 (cited in `master-practice.md`; decision file not re-opened here, UNVERIFIED) |
| 02 org unit tree | its own tree; unit names, parent | `org/units.ex` (routes in `org/org.ex`) | `OrgStructureWrite` | no tenant field on a unit; no unit types or levels list (UNVERIFIED beyond `priv/modules/org/entity_definitions/org_unit.json`, field list not read) |
| 03 positions, employees | own posts and people; transfer between units | `org/people.ex`, `org/org.ex` | `OrgStructureWrite` / `OrgEmployeesWrite` | no extra person attributes; no working-time or calendar data on the employee (not found in the files read) |
| 04 location tree | `node_kind` is free text, so a tenant names its own levels (site, building, rack, bin); unbounded depth; optional `segment` (no dash) and `address` | `lib/letflow/modules/locations/tree.ex`; `lib/letflow/modules/locations/locations.ex` | `LocationsWrite` | the allowed key list is fixed (`lib/letflow/modules/locations/tree.ex`); `parent_id` and `code` are not updatable (`lib/letflow/modules/locations/tree.ex`); no address-composition template |
| 05 org unit to location link | the links themselves | `locations/links.ex` | `LocationsWrite` | one link kind only (rule list not re-read, UNVERIFIED) |
| 06 catalog load | the file content: units, items, counterparties, and per row `kind` (material/service), `tracking_policy` (none/lot/serial/expiry), unit `dimension`, `default_location_id`, physical attributes | `priv/modules/catalog_items/entity_definitions/catalog_item.json` (`kind`, `tracking_policy`, `default_location_id` description); `catalog_uom.json` (`dimension`) | file loader: TENANT_ADMIN (BP-MASTER-06) | the four loadable types are a fixed list, `lib/letflow/modules/catalog_items/catalog_items.ex`; `kind` and `tracking_policy` enums are fixed in the pack; conversion factors are not stored and never applied (`lib/letflow/modules/catalog_items/catalog_items.ex`, `catalog_uom.json` description) |
| 07 org/location/code load | rows of units, places, tags, assignments | `lib/letflow/modules/locations/import.ex` (importable and required columns), `lib/letflow/modules/codes/codes.ex` | TENANT_ADMIN | the column list and type list are fixed |
| 08 lots | lot code, producer, mark, expiry date `YYYY-MM-DD`, quality status | `catalog_items/lots.ex` (`@create_keys` 31, `@update_keys` 40) | `CatalogLotsWrite` / `CatalogLotQuality` | the key lists are fixed (`@create_keys`, `@update_keys` in `lots.ex`); `quality_status` is a core attribute of `@create_keys` and after birth only `Lots.set_lot_quality/4` changes it; no extra lot attribute; lot tracking is decided per item by `tracking_policy` (whether posting enforces it: not traced, UNVERIFIED) |
| 09 codes | which codes it receives (bulk of at most 1000), assign, release, retire | `lib/letflow/modules/codes/writes.ex` | `CodesWrite` | kinds fixed `barcode qr epc tid` (`lib/letflow/modules/codes/writes.ex`); no tenant number series or code mask (not found: `git grep -n -E "number_series|numbering|mask"` over the four module folders returned no hit) |
| 10 labels | which code to print, Code 128 or QR | `lib/letflow/modules/codes/labels.ex` | `CodesRead` (UNVERIFIED which of read/write the print route needs) | only `barcode` and `qr` are printable (`labels.ex`, else `kind_not_printable`); no label layout, size or text template (none found in `labels.ex` region read) |
| 11..19 security | roles granted to its users (tenant roles, never PLATFORM_ADMIN); API tokens | `docs/roles.md` | TENANT_ADMIN | permission atoms are core; a new one is a core change; refusal rules (uniform 404, idempotency) are not switches |

Not a customization point (stated so nobody looks for it): statuses. Code status is `retired` or live in code (`lib/letflow/modules/codes/writes.ex`),
the item and unit `active` flag is boolean, a legal entity is live or retired; no tenant-defined status list exists.

## 2. Gaps: hard-coded in core, configurable in the books

Each gap: what is fixed, the sources, three options (a customization point, b module setting, c core change), recommendation.
All source claims are UNVERIFIED (section "Sources"); the code facts are read.

| # | Gap | Fixed in code | Books (S1/S2/S4) | (a) customization point | (b) module setting | (c) core change | Recommendation |
|---|---|---|---|---|---|---|---|
| G1 | Tax identifier of a legal entity | 12 digits only, `lib/letflow/modules/org/masters.ex` | S1/S2: a format is agreed per data owner and country; a multi-country tenant needs more than one | tenant-defined format on the entity type (needs the type to stop being module-managed) | module setting `id_format` per tenant (pattern + label), default the 12-digit rule | a second id field with its own check | (b): the manifest has `settings_schema: nil` (`lib/letflow/modules/org/org.ex`), so adding one is the smallest step. OWNER FLAG: a country rule is not a tenant choice; the owner decides whether other countries are in scope at all |
| G2 | Unit of measure conversion | conversion factors not stored, never applied (`lib/letflow/modules/catalog_items/catalog_items.ex`); only `dimension` | S4: units have a base unit and factors; receipts in a purchase unit | factor table as a tenant record type | none fits | core change: factor on `catalog_uom` plus a conversion function at posting | (c), as the plan "U2/U3" already says (`lib/letflow/modules/catalog_items/catalog_items.ex`). A tenant cannot hold it: posting is core. OWNER FLAG |
| G3 | Item types and tracking | `kind` material/service, `tracking_policy` none/lot/serial/expiry, closed enums (`catalog_item.json`) | S4: item types and tracking are tenant lists in most ERPs; S1: code lists are governed per organisation | tenant-extendable enum (values stored as data) | module setting listing allowed values | core change to the pack enum | (a) for `kind` only if a posting rule never switches on it; the `tracking_policy` values drive behaviour, so they stay core (reason: a new value has no posting rule). Flag `kind` for the owner |
| G4 | Extra attributes on master records (item, unit, lot, employee, unit of the org tree) | field lists fixed in pack JSON; generic entity routes refuse (`entity_type_managed`) | S1/S4: user-defined attributes on master records are normal | custom-field table linked by record id, defined by a tenant admin | module setting naming extra field list | core change per request | (a). This is the largest gap: every process of 02, 03, 06, 08 is hit. Needs a design decision on whether the entity-type mechanism may be partly open (a `manages_entity_types` entry with a tenant extension block, UNVERIFIED that the pack format can express it). OWNER FLAG |
| G5 | Code numbering and identifier format | tenant imports or receives codes; kinds fixed (`lib/letflow/modules/codes/writes.ex`); no series, no prefix, no check digit (grep above; `master-practice.md` lists "no GS1 check-digit validation") | S3: identifier structure and check digit are defined by the standard and by the issuer's prefix; S4: number ranges per tenant | tenant prefix/mask record | module setting `code_prefix`/mask | core generator with check digit | (b) for a prefix; the check digit is (c) because it is a standard, not a tenant choice. Not the same as the number series of stock documents (another area) |
| G6 | Label layout | Code 128 or QR only, no layout (`lib/letflow/modules/codes/labels.ex`) | S3: symbology by use; layout per site is practice | tenant label template | setting: paper size, text lines | core: more symbologies | (a), once the print path accepts a template; symbologies stay (c). UNVERIFIED: other print routes in the product (print_forms) may already offer templates; not read here |
| G7 | Location address composition | the scannable address is composed at create from `segment`s and cannot change afterwards (`lib/letflow/modules/locations/tree.ex` leaves `parent_id` and `code` out of the updatable list) | S4: a warehouse address scheme is chosen per site, and restructuring is a normal event | none needed | module setting: separator, pad width | core: a move/re-address function | (c): a re-address must update every dependent balance and code; that cannot live in a tenant. OWNER FLAG |
| G8 | Retention of retired records | retire not delete, no purge of masters (BP-MASTER-01 steps 3, 6) | S1: archive rules per data class and legal period | tenant retention period | module setting (days) | core purge function | keep retire-only; ask the owner for the legal period before building. Tenant deletion is a platform process, not this area |
| G9 | Duplicate rules | only the BIN is unique among live entities (`lib/letflow/modules/org/masters.ex`); item `code` unique per type by index (`uq_catalog_uom_code` in `catalog_uom.json`, item index not re-read) | S1/S2: matching rules (name, address, tax id) are tuned by the steward | tenant match rule list | module setting: fields to compare | core duplicate check | defer: no process asks for it today; record for the backlog |

## 3. What cannot live in a tenant (flag for the owner)

1. G1 country rule for the tax identifier: a legal or country fact, the owner decides the scope.
2. G2 unit conversion: needs a posting function; core by nature.
3. G3 `tracking_policy` values: each value needs posting behaviour; core.
4. G5 check digit and symbologies: defined by an external standard, not by a tenant.
5. G7 re-addressing a location: touches balances and codes; core.
6. All security rules (BP-MASTER-11..19): roles are a closed set (`docs/roles.md`), uniform 404 and idempotency are not switches.

Decision requested from the owner: (i) whether G4 (tenant custom fields on master records) is opened, since it unblocks G3 `kind` and
parts of G6 at one cost; (ii) the country scope for G1.

## 4. Limits of this audit

Not read, so every cell marked UNVERIFIED stands: the locations manifest `settings_schema`, `org_unit.json`, `org_employee.json`,
the item unique index, the permission the print route needs, the pack format's room for tenant extension, decision D-065, and the
books themselves (S1-S3). No test, no QA run, no map status changed (docs only).

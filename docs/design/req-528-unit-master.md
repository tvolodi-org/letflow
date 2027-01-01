# REQ-528 design: unit master (scale and dimension), item units, rounding and tolerance

Task T-5652, 2027-01-01. Design only, no code. Read on `origin/main` `22ca27ae4`. **[V]** = read in the named
file at that commit; **[G]** = a proposal or assumption the build slice must check. Requirement: REQ-528 in
`docs/requirements.yaml` (`status: pending`; issue #2888 was closed on 2026-10-20 with the label
`state:blocked`, and the requirement's fields are not on main). Design it follows:
`lib/letflow/design/gh2660-wms-quantity.md`.

## 0. Summary

REQ-528 was written before MES units work landed. Built as written it would duplicate a table, clash with
an existing field and let a stock line name a unit that posting does not convert.

| REQ-528 item | State on main | This design |
|---|---|---|
| `catalog_uom.decimal_scale` | not built | add as written |
| `catalog_uom.dimension` (string) | built as an enum: `mass`, `volume`, `count`, `other` | keep the enum |
| type `catalog_item_uom` (`factor`, `active`) | `catalog_uom_conversion` does this job | do not add a second table (question Q1) |
| `catalog_item.rounding_mode`, `tolerance_abs` | not built, no reader exists | add only if wanted now (question Q2) |
| `item_uom_valid?` accepts alternate units | base unit only | do not widen (question Q3) |
| HARD BLOCK on the read facade and ledger L1-L4 | both are on main | block no longer holds |
| AC9: a new strict decimal is refused on a tenant with records | no longer true | upgrade is class A |

## 1. What is on main

**Masters** (`priv/modules/catalog_items/entity_definitions/`) **[V]**

* `catalog_uom.json`: `code`, `name`, `active`, the external ref pair, and an optional queried enum
  `dimension`. No scale.
* `catalog_item.json`: `base_uom_id` (a string, no foreign key), `tracking_policy`, optional strict decimals
  `density_kg_per_l`, `net_mass_kg`, `net_volume_l`. No rounding mode, no tolerance.
* `catalog_uom_conversion.json`: `from_uom_id`, `to_uom_id`, strict `factor` (24/9), optional `item_id`,
  `active`. 1 `from` = `factor` `to`. An item row overrides the general row of the same pair.

**Code** **[V]**

* `lib/letflow/modules/catalog_items/catalog_items.ex::item_uom_valid?`: true only for the item's base unit.
* `lib/letflow/modules/catalog_items/conversion.ex::convert`: pure converter, result rounded half up to 9
  decimals. `lib/letflow/modules/catalog_items/convert_read.ex::run` serves `GET /convert`. No posting path
  calls it; `docs/design/mes/13-phase1-plan.md` section 4 (owner A.6) says conversion on request only, never
  silent, overriding "conversion at posting" of REQ-504.
* `lib/letflow/modules/catalog_items/import.ex::row` writes units, items and counterparties (lots go through
  `LotImport`). `lib/letflow/modules/catalog_items/items.ex::create_item` writes one item by hand.
* **Nothing writes `catalog_uom_conversion`:** the type has no import function and no write route
  (`catalog_items.ex`, `import_functions`). A real tenant therefore cannot fill the table the converter reads.

**Quantities and the ledger** **[V]**

* The static `units` table of the quantity design (scale, dimension, tolerance per unit, in the stock
  registration) was not built: `lib/letflow/modules/stock/stock.ex` declares no `units`, and there is no
  `Letflow.Ledger.Quantity`. So no rounding or tolerance exists per unit either.
* A document quantity is accepted with up to 9 decimals whatever the unit
  (`lib/letflow/modules/stock/documents/shape.ex::quantity_text`). The screen shows at most 3
  (`web/src/lib/formatQuantity.ts::formatQuantity`).
* `ledger_leg` has the conversion and tolerance columns, but the insert never fills them;
  `quantity_scale` is the digit count of the posted value, not a unit scale
  (`lib/letflow/ledger.ex::leg_map`).
* A balance key pins its unit at the first posting; another unit is refused `unit_mismatch`.
* The read facade exists (`lib/letflow/entities/handler_writes.ex::read`, REQ-829, OQ-R4).

## 2. Data model and migration

No Ecto migration. Entity tables follow the definitions at activation and promotion. Edit the JSON sources,
regenerate `pack.json` with `priv/modules/catalog_items/generate_pack.exs`, bump the module version (next free
after `0.9.0`).

| Type | Field | Shape | Absent means |
|---|---|---|---|
| `catalog_uom` | `decimal_scale` | integer, min 0, max 9, optional, not queried | 9 (no restriction, as today) |
| `catalog_item` (Q2) | `rounding_mode` | enum `half_up`, `half_even`, `half_down`, `up`, `down`; optional, not queried | `half_up` |
| `catalog_item` (Q2) | `tolerance_abs` | strict decimal 30/9, `non_negative`, optional, in the item's base unit | no tolerance |
| `catalog_uom_conversion` (slice B) | `external_ref_system`, `external_ref_id` | optional queried strings, no new unique constraint **[G]** | hand row with no import key |

**Dimension.** The quantity design also names `length` and `pack`. Keep the four built values: a length unit
is `other`, a pack unit is `count`. `dimension` is queried, so it has a column with a database check, and
`lib/letflow/modules/upgrade_plan.ex::classify_entity` rates widening it class B, which an upgrade refuses
without a step that no step kind provides. The converter needs only `mass` and `volume` (density bridge).

**Alternate units (instead of `catalog_item_uom`).** An item's alternate unit is a `catalog_uom_conversion`
row with that `item_id`: `from_uom_id` = the alternate unit, `to_uom_id` = the base unit, `factor` = base units
per one alternate unit (the meaning of the ledger's `conversion_factor`). Its precision stays 24/9. REQ-528
asks 30/12 with a minimum of `0.000000000001`; widening is a class B change on an existing field.

**Existing tenants.** Optional added fields are class A (`upgrade_plan.ex::classify_entity`), applied by the
module upgrade with no data step. No backfill. AC9's expected refusal is stale:
`lib/letflow/entities/definitions.ex::strict_difference` no longer refuses a strict decimal that the active
version did not declare (T-1882). Until a tenant is upgraded its module writes answer `upgrade_required`
(runbook `docs/runbooks/wms-foundation.md`, Catalog module limits).

**Import.** A re-import replaces the whole row, so a file without the new column clears the value. Check that a
CSV cell reaches an integer field as an integer **[G]**. The converters under `scripts/pilot/` need no new
column unless the pilot wants a scale loaded.

## 3. Effect on ledger quantities and existing rows

**REQ-528's own scope changes no ledger row, balance or posting.** The fields are stored only.

For the later slice that enforces `decimal_scale` (not part of REQ-528) **[G]**:

* Check in the module's document validation before posting, never in the pure policy `declare/2`.
* Refuse an entered quantity with more decimals than the unit allows; never round it.
* Apply to receipt, opening and a counted quantity. Do not apply to outbound lines or reversals: an existing
  balance with more decimals than a newly set scale must still be able to reach zero.
* Old legs and balances stay as they are. No rewrite: ledger rows are immutable and digested.
* Every path that takes a quantity needs the check: documents, opening import, count sheet, quick count,
  workbook import, voice, the old-app writes, asset kind change, MES batch movements. The slice must list
  them from the tree, not from this sentence.

**Rounding mode.** With no conversion at posting, its one possible reader is the converter, which is fixed at
half up to 9 decimals. Using the item's mode and the target unit's scale there changes the answer of
`GET /convert`, so it is its own slice.

**Tolerance.** It compares a measured quantity with an expected one (inclusive, absolute, base unit; no
percent). It is a control only when the expected quantity is read on the server from the source document line;
a value typed by the poster only catches mistakes. That is ledger slice L7 work and is not designed here.

**Why `item_uom_valid?` must not be widened now.** Its callers are stock document checks, opening checks, the
count sheet, asset kind change, and MES recipes and work orders **[V]**. All would start accepting an
alternate unit at once, with no conversion. `lib/letflow/modules/stock/handlers.ex::check_base_uom` would
still refuse the incoming side at posting, so a document could issue and then fail; an outgoing line would meet
the ledger's unit pin instead. If a line should later accept "3 boxes", it must store the entered unit and
quantity, convert visibly to the base unit before posting, and post the base unit only.

## 4. Routes and permissions

REQ-528's fields need **no new route and no new permission**.

| Write | Path | Gate |
|---|---|---|
| unit scale, conversion rows (slice B) | existing `POST /entities/records/:entity_type/import` | its existing gate |
| item rounding and tolerance | the same import, and `POST /api/v1/modules/catalog_items/items` (add to its allow-list) | `CatalogItemsWrite` for the latter |
| read a conversion | existing `GET /api/v1/modules/catalog_items/convert` | `CatalogConversionRead` |

Generic record writes to these types stay refused (`entity_type_managed`). The manifest `permissions` and
`role_grants` do not change.

**Not in scope, named for later.** There is no screen or route to edit a unit, a conversion row or an existing
item. If wanted: routes under `/api/v1/modules/catalog_items` for units and conversions behind a **new**
permission (working name `CatalogUomWrite`), and `PATCH /items/:id` behind the existing `CatalogItemsWrite`.
Who gets a new permission is the owner's decision.

## 5. Build slices

| Slice | Content | Needs | Tests |
|---|---|---|---|
| A | `catalog_uom.decimal_scale`: definition, pack, version, runbook line | none | definition literals, import valid and refused (-1, 10, 1.5), upgrade plan class A, pack drift, previous-pack pin |
| B | import function for `catalog_uom_conversion` with the two external-ref fields | Q1 | units and item resolved by external id; cross-tenant negative; zero or negative factor refused; audit entry; `GET /convert` answers from an imported row |
| C | `catalog_item.rounding_mode`, `tolerance_abs`: definition, pack, `create_item` allow-list | Q2 | bounds and enum refused, hand create, upgrade class A |
| D | new requirement: enforce the unit scale on stock quantities (section 3) | A | per path: refused on inbound, outbound drains a finer balance, reversal unaffected |
| E | new requirement (ledger L7): tolerance against the source line, rounding in the converter | C, Q2, Q3 | not designed here |

A and C can be one pull request (same files and version bump). B and D are separate: B is a write path on
tenant data (security review), D touches stock, where one task at a time may change the module.

Amend REQ-528 before a build: scope 1 (dimension stays), scope 2 and AC 1, 2, 4, 5 (no `catalog_item_uom`; the
module manages five types today, not two or three), AC 7 (there is no per-unit rounding or tolerance in L1-L4
to describe), AC 9 (class A, no refusal), and the HARD BLOCK.

## 6. Open questions (owner or product manager)

* **Q1.** One table for item units: use `catalog_uom_conversion` (recommended), or add `catalog_item_uom` as
  REQ-528 says? Two tables could give two different factors for the same item and unit.
* **Q2.** Store rounding mode and tolerance on the item now, with nothing reading them, or wait for the slice
  that uses them (recommended: wait, and build A and B first)? Decision 0057 D10 says scales and tolerances
  are "configurable per item class"; no item class exists, so per item is the nearest.
* **Q3.** Should a stock line ever accept a unit other than the item's base unit? Recommended: not until
  someone asks; it needs the entered-quantity fields on lines and an explicit conversion step.

# Master data: common practice and sources (companion of master.md)

Docs only (T-3897, D-251/D-252). `docs/bp/master.md` is generated from `master.json` by
`scripts/bp/bp_doc.py` and its gate (`bp_doc.py --check`) fails on any hand edit, so this section lives in
this companion file, linked from the area's gaps. Code lines are on origin/main at the time of writing
(`lib/letflow/modules/...`). Nothing here changes a status.

## Common practice and sources

The area (legal entities, org tree, positions, employees, location tree, items, units, counterparties,
lots, codes) is "master data management": one owned, identified, de-duplicated record per real thing, kept
by an accountable role, retired not deleted, and referenced by the transactions.

| # | Source | What the area takes from it | Check |
|---|---|---|---|
| 1 | DAMA-DMBOK2 (DAMA International, 2nd ed., 2017), the chapter "Reference and Master Data Management" | one golden record per entity; stewardship by a named role; retire instead of delete; unique business keys | UNVERIFIED (book not opened in this step; no chapter number or page claimed) |
| 2 | GS1 General Specifications (GS1, current release) and ISO/IEC 15417 (Code 128 symbology) | item and location identifiers carried as barcodes; Code 128 for labels | UNVERIFIED (standard text not opened; clause numbers deliberately not cited) |
| 3 | ISO 8000 series (data quality), master data part | identified, checked, traceable data | UNVERIFIED (part number not confirmed; none cited) |
| 4 | Common ERP practice for batch/lot control (a lot has a code, a producer and an expiry date) | lots of an item | practice, not a standard |

Where the code follows it (read from code):

- Unique business key, retire not delete: a live legal entity BIN is unique, `bin_taken`
  (`lib/letflow/modules/org/masters.ex`); the BIN is exactly 12 ASCII digits (`lib/letflow/modules/org/masters.ex`); a retired entity is
  hidden, never deleted (BP-MASTER-01 steps 3 and 6).
- Hierarchy by parent link only, no stored path or depth (`lib/letflow/modules/locations/locations.ex`); cycle refused
  (BP-MASTER-19).
- Identifiers as codes: kinds `barcode qr epc tid`, bulk receive of at most 1000 (`lib/letflow/modules/codes/writes.ex`);
  labels are Code 128 or QR (`lib/letflow/modules/codes/labels.ex`, `codes/code128.ex`).
- Lots: code, producer, mark, expiry date `YYYY-MM-DD`, quality status (`catalog_items/lots.ex`, `@create_keys` and
  `@update_keys`; after birth only `Lots.set_lot_quality/4` changes the status).
- Stewardship: writes need a named permission (`OrgStructureWrite`, `CatalogLotsWrite`), see BP-MASTER-11.

Not claimed: no GS1 check-digit validation, no ISO 8000 conformance, no duplicate matching beyond the BIN
(grep of `lib/letflow/modules/{org,codes,catalog_items,locations}` for "check digit", "gtin", "gs1" is
UNVERIFIED in this step: only the files named above were read).

## CORE / TENANT CUSTOMIZATION per process

Rule (D-251/D-252): the core is the functionality as in the books; tenant customization is the preferred
way, not an absolute rule. A deviation that cannot live in a tenant is stated with the reason and the three
options: (a) a customization point, (b) a module setting, (c) a core change; it is flagged for the owner.

| Process | CORE (as in the books) | What a tenant may change today | What it cannot, and the options |
|---|---|---|---|
| BP-MASTER-01 legal entities, sites | unique key, retire not delete, 12-digit BIN | add or retire its own entities and sites (data); the module has no settings: `settings_schema: nil` (`lib/letflow/modules/org/org.ex`) | the BIN rule is a country rule (D-065, `lib/letflow/modules/org/masters.ex`): another country's tax id needs (a) a customization point on the id format, (b) a module setting naming the format, or (c) a core change. OWNER FLAG: undecided |
| BP-MASTER-02/03 org units, positions, employees | tree of units, positions, employees, transfer | its own tree and posts (data) | no custom fields on these types found in the files read (UNVERIFIED beyond `lib/letflow/modules/org/people.ex`): options (a) or (c) |
| BP-MASTER-04/05 locations and links | free level names, unbounded depth, optional address segment (`lib/letflow/modules/locations/locations.ex`) | level names (`node_kind` is free text), segment, tree shape | the scannable address composition is fixed at create; changing it afterwards: option (c) |
| BP-MASTER-06/07 file loads | generic import with dependency order | the file content | the loadable types are a closed list in the import (`catalog_items/import.ex`, `org/import.ex`, `locations/import.ex`, `codes/import.ex`): a new type is option (c) |
| BP-MASTER-08 lots | code, producer, mark, expiry, quality status | values of its lots | the key lists are fixed (`@create_keys`, `@update_keys` in `catalog_items/lots.ex`): an extra lot attribute is option (a) or (c) |
| BP-MASTER-09/10 codes and labels | kinds, assign, release, retire, Code 128 / QR labels | which codes it receives (up to 1000 per batch) | kinds list fixed (`lib/letflow/modules/codes/writes.ex`), label formats fixed (`lib/letflow/modules/codes/labels.ex`): a new kind or label layout is option (b) or (c) |
| BP-MASTER-11..19 security | role matrix, uniform 404, idempotency | roles granted to its users (tenant roles, never PLATFORM_ADMIN) | the permission atoms are core; a new permission is option (c) |

Honest limit: whether each area type exposes tenant-defined fields through the entity-type definition
mechanism was not traced in this step; the "no custom fields" cells are UNVERIFIED and need a read of the
definitions before they are relied on.

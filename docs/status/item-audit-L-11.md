# Item audit: L-11 "WMS locations master"

**Item** (the dashboard table `items` of the team database, read 2 Jan 2027):
`L-11`, title "WMS locations master", outcome "Warehouse locations with unique scannable
addresses", status on the dashboard **designed**.

**Checked against the product at `origin/main` = `d5af685abd53861e79fe11e7a6d49217be844ccf`**
(2 Jan 2027). The check was read-only: no code, no map row and no status was changed. The
outcome was read against the code, not against the requirement text: every part below was
confirmed by reading the file that holds it.

## How the outcome was split

The outcome names three things, and each was checked on its own:

1. **Warehouse locations** — a master of the places goods are kept at.
2. **Unique addresses** — every place carries an address and no two places share one.
3. **Scannable addresses** — the place can be found by reading a label.

The base document of the outcome is MD-02 of the WMS draft
(`docs/WMS/WMS_Procurement_Requirements_Draft.md`), whose acceptance evidence is "A location
scan resolves to one active address". Part 3 is therefore two questions: does a place carry
something a scanner can read, and does reading it name the place?

## The parts

| # | Part of the outcome | Built / NOT built | File evidence |
|---|---|---|---|
| 1 | A master of warehouse locations: one tree of places, a free kind per level, no depth bound, retire and never delete | **built** | `lib/letflow/modules/locations/locations.ex::Letflow.Modules.Locations` (the module, two entity types); `lib/letflow/modules/locations/tree.ex::create_node/3`, `::move_node/4`, `::update_node/4`, `::retire_node/3`, `::descendant_ids/2`; the write routes of `lib/letflow/modules/locations/router.ex` (`POST /api/v1/modules/locations/nodes` and three more); `priv/modules/locations/entity_definitions/location_node.json`; the screen `web/src/modules/locations/LocationTreePage.tsx::LocationTreePage` at `admin/locations` with the messages of `web/src/modules/locations/locationsMessages.ts` (en, ru, kk) |
| 2 | The places are warehouse places: the seven warehouse types and the mark of a place that belongs to a customer | **built** | `priv/modules/locations/entity_definitions/location_node.json` (`location_type` = receiving, pick, ship, reject, quarantine, custody, outdoor; `customer_location`); the form of `web/src/modules/locations/LocationTreePage.tsx::LocationTreePage` |
| 3 | The address is unique: no two places of a tenant share one | **built** | `priv/modules/locations/entity_definitions/location_node.json` (`uq_location_node_address` over `address`, beside `uq_location_node_code` and `uq_location_node_external_ref`); the same three constraints in `priv/modules/locations/pack.json` (the pack is what a tenant install turns into DDL); `test/letflow/modules/locations/behaviour_test.exs` (the case H-1c, an existing non-null address is a `:unique` violation on address); `test/letflow/modules/locations/create_node_test.exs` (the cases "duplicate code and duplicate address come back as a tuple, nothing written" and "a second warehouse composing an existing address is refused") |
| 4 | The address is a real warehouse address, composed from the tree | **built** on the screen path | `lib/letflow/modules/locations/tree.ex::create_node/3` (the option `:address_pattern` set to `:segments` composes the address from the ancestors' segments and the node's own segment, joined with `-`); the body key `address_pattern` of the create route in `lib/letflow/modules/locations/router.ex`; `web/src/modules/locations/LocationTreePage.tsx::LocationTreePage` (the create form offers "Free address" or "Compose the address from the segments"). The address is composed once and is never rewritten by a move or a segment change (decision 0066). **One path differs:** the import takes the address as the file gives it and does not compose it (`docs/runbooks/wms-foundation.md`, the limits of the locations module, item 14; `lib/letflow/modules/locations/import.ex::row/3`) |
| 5 | The place carries a scannable label, and a scan names the place | **built** (the label carries a code, not the address — see part 7) | A barcode or QR tag is assigned to the place: `lib/letflow/modules/codes/writes.ex::assign_code/5` (the target types are `location_node`, `catalog_item`, `catalog_lot`); the label is printed: `lib/letflow/modules/codes/labels.ex::render/1` with `lib/letflow/modules/codes/code128.ex::encode/1` (up to 1000 Code 128 / QR labels, the route `POST /api/v1/modules/codes/labels`); the screen of the place carries the codes: `web/src/modules/locations/LocationTreePage.tsx::LocationTreePage` (the tab "Codes", `web/src/components/record-codes/RecordCodes.tsx::RecordCodes`); the scan answers: the route `POST /api/v1/modules/codes/resolve` of `lib/letflow/modules/codes/router.ex`; the phone scans: `apps/mobile/lib/features/codes/scan_screen.dart::CodesScanScreen` (camera or typed fallback, posted to that resolve route); the person who does the work may scan: the manifest of `lib/letflow/modules/codes/codes.ex` grants `CodesRead` to the storekeeper (`role_grants: %{STOREKEEPER: [:CodesRead]}`) |
| 6 | The place is found by its own address, on the screen | **NOT built** | The tree screen has no search field: `web/src/modules/locations/LocationTreePage.tsx::LocationTreePage` loads the places of the tenant in pages (`web/src/modules/locations/LocationsShell.tsx::useLocationRows`, the filters are only `deleted` and `active`) and shows the tree; the only search on the screen is inside the pickers of the parent and of the move target (`web/src/modules/locations/LocationsShell.tsx::LocationsPickerField`), which filter the places already on screen |
| 7 | The place is found by its own address, through the server | **NOT built** | `lib/letflow/modules/locations/locations.ex::lookup_by_address/2` finds the live place whose stored address is exactly the given text, but nothing reaches it: no route in `lib/letflow/modules/locations/router.ex`, no caller in `lib/` outside the module, no screen in `web/src/`. `docs/runbooks/wms-foundation.md` (the limits of the locations module, item 6) states it: "`lookup_by_address/2` finds a node by its `address`; there is no route for it" |

### What parts 6 and 7 mean together

A worker who reads the address of a place off a shelf has no way to ask the system for that
place by the address: the screen has no field to type it in, and the server has no route that
answers it. What works today is the **barcode** path of part 5 — the place carries a code tag,
the label is printed, the phone scan names the place. The address itself is a unique, composed
label that the system shows but does not look up.

## The true status: `on_qa`

**Why not `designed` (what the dashboard says today):** the module is merged, the screens are
there and the requirement entries of the master are closed. The module
`lib/letflow/modules/locations/locations.ex::Letflow.Modules.Locations` is at version 0.5.0.
In `docs/requirements.yaml` the entries REQ-625 (the skeleton), REQ-645 (the tree with a free
kind per level), REQ-646 (move, update, retire, subtree read), REQ-644 and REQ-662 (the org
unit links), REQ-652 (the import of the tree), REQ-666 (the write routes), REQ-705 (the audit
entry of every write) and REQ-734 (the both-or-neither external reference and the read function
that finds a place by its scanned address) are all `status: done`. The map of the area agrees:
in `docs/bp/master.json` the row BP-MASTER-04 ("Maintain the location tree") and the row
BP-MASTER-05 ("Link org units to locations") are `implemented`.

**Why `on_qa`:** a user can use it on QA. `locations` is one of the default modules of a new
tenant (the `@default_modules` of `lib/letflow/tenant_provisioner/config.ex`, the list
`org, locations, catalog_items, stock`, merged 9 Nov 2026 in #4118), the UAT inventory installs
it together with the other master modules (`scripts/uat/bp_inventory.py`, the `master` row),
the write routes answer and the screen is at `admin/locations` in en, ru and kk. The UAT
scenario of the tree (`test/uat/processes/BP-MASTER-04-location-tree.json`) has a dry run
against a QA tenant and covers create, rename, the refusal of a retire while a child lives,
a move and two retires.

**Why not `accepted`:** two parts of the outcome are not built (parts 6 and 7), and the UAT
scenario of the tree does not touch the address at all — it never creates a place with an
address, never refuses a duplicate one and never scans one. The dashboard entry has to wait
for the slices below.

## The NOT built parts and the slices that build them

### Part 6 — the screen cannot find a place by its address

**Slice (buildable): "Locations: the tree screen finds a place by its address"**

- *Acceptance criteria.* The tree screen of `admin/locations` has one search field. Typing the
  exact address of a place (the text a barcode scanner types) selects that place and shows it
  in the detail panel, with its code and its name. A text that matches no place says so and
  changes no selection. The match is exact — no trimming, no case folding — like
  `lib/letflow/modules/locations/locations.ex::lookup_by_address/2` compares. A place of
  another tenant is never found. The search reads the places the screen already loads and
  asks the server nothing.
- *What it needs.* Nothing new: the screen already loads the places of the tenant, so the
  search is a filter over the rows on screen, the way the pickers of the parent and of the
  move target already filter them. No new route, no new permission, no new grant, no key and
  no money. The work is one field and one filter in
  `web/src/modules/locations/LocationTreePage.tsx::LocationTreePage`, plus the three
  languages of `web/src/modules/locations/locationsMessages.ts`.

### Part 7 — the server cannot answer "which place has this address"

**Slice (needs the owner): "Locations: a read route that finds a place by its scanned
address"**

- *Acceptance criteria.* A route of module `locations` answers the live place whose stored
  `address` is exactly the given text. An unknown address, the address of another tenant, a
  retired place and a soft-deleted place answer the same way, so a caller cannot tell them
  apart (INV-5). A malformed body is refused with the typed reason, never a 500 (INV-8). The
  route writes nothing. The route is refused to a role without the read permission, and the
  place of the answer is the one the tenant owns.
- *What it needs — and why it needs the owner.* The module grants no read permission today:
  the manifest of `lib/letflow/modules/locations/locations.ex` has `role_grants: %{}` and
  `permissions: []`, and only the tenant administrator and the platform administrator hold
  `:LocationsWrite`. A route that the worker who scans may use therefore needs **a new
  permission atom and a new grant**, and the owner decides who holds it. The function itself
  is already there and is already tested
  (`test/letflow/modules/locations/lookup_by_address_test.exs`).

**Left over: Locations: the tree screen finds a place by its address** (the buildable slice of
part 6).

## Limits of the module that are not slices of this outcome

These are real gaps of the code, but the outcome of L-11 does not ask for them, so they are
not slices. They are listed so that nobody reads this report as a clean bill of health.

- **The places screen of the web app is closed to the worker.** `admin/locations` is guarded by
  `:LocationsWrite` (`web/src/modules/locations/locationsRoutes.tsx::locationsRouteObjects`),
  so only the tenant administrator opens the tree of the places. The scan of part 5 is open to
  the storekeeper (`CodesRead`), but the answer of the scan carries the value of the code and
  the id of the place, not the address the worker reads on the shelf. The owner decides whether
  the places are a master only the administrator keeps, or a list the worker may open; that is
  a grant, so it belongs to the owner.
- **A tenant that installed `locations` 0.1.0 or 0.3.0 is not upgraded.** The module upgrade
  of decision 0055 is not built, so such a tenant keeps the three-value `node_kind` and the
  text `parent_id` of the first version
  (`docs/runbooks/wms-foundation.md`, the limits of the locations module, items 8 and 13).
- **The size, capacity, load limit, storage mode and temperature band of MD-02 are not in the
  place.** They are not part of this outcome, and they need the exact-decimal quantity type
  and the customer's own values (`docs/runbooks/wms-foundation.md`, item 6). They belong to the
  assets phases (L-17 to L-21), not to L-11.
- **The place is not linked to the stock ledger yet.** No ledger code exists for a place, so a
  movement cannot yet check that the place is linked to the org unit of the movement
  (`docs/runbooks/wms-foundation.md`, item 11).

## How to re-check this report

Every row was read from the tree at the revision named above. The commands that reproduce the
load-bearing facts:

- the module and its manifest: `lib/letflow/modules/locations/locations.ex`,
  `lib/letflow/modules/locations/tree.ex`, `lib/letflow/modules/locations/router.ex`
- the shape of the place: `priv/modules/locations/entity_definitions/location_node.json` and
  `priv/modules/locations/pack.json`
- the scan path: `lib/letflow/modules/codes/codes.ex`, `lib/letflow/modules/codes/router.ex`,
  `lib/letflow/modules/codes/labels.ex`, `apps/mobile/lib/features/codes/scan_screen.dart`
- the screens: `web/src/modules/locations/LocationTreePage.tsx`,
  `web/src/modules/locations/LocationsShell.tsx`, `web/src/components/record-codes/RecordCodes.tsx`
- the map and the requirements: `docs/bp/master.json`, `docs/requirements.yaml`
- the limits: `docs/runbooks/wms-foundation.md`
- the QA reach: `lib/letflow/tenant_provisioner/config.ex`, `scripts/uat/bp_inventory.py`,
  `test/uat/processes/BP-MASTER-04-location-tree.json`

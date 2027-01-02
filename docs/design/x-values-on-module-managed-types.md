# How a tenant writes `x_` values on module-managed types

Status: **ACCEPTED** (owner decision of 2 January 2027, "all as recommended"; the choices are
recorded in section 9). Built in slices: **I6 is built** (the catalog flag
`:non_extensible_entity_types`, the closed-type list of every platform module and the rule that a
module may not use an `x_` key) and **I3 is built** (the merge into the write validation: a module
write carries the stored `x_` values through, a module route drops an `x_` key of the body, a
managed import refuses an `x_` column by name, and the spec refuses a default that breaks its own
bounds). I2b (the values route and the permission
`EntitiesExtensionValuesWrite`) and I4 (the read surface) are still to come.

Answers findings F-550-1 and F-550-2 of `docs/status/after-merge-review-t5649.md`. It builds on
`docs/migration/decisions/0067-tenant-x-extension-layer-over-module-entity-types.md` (called
"0067" below). That file number is shared by two records; this one means the tenant `x_` layer.

Read on `origin/main` at `37bfd9ae7`. Re-read for the slice I6 build on `origin/main` at
`d5af685ab`; the code claims of sections 1, 4 and 6 were checked against that revision.

## 1. The problem

0067 lets a tenant add `x_` fields to a module's entity type. Nobody can fill them.

- **F-550-1.** 0067 says the values are written through the ordinary record write path. That
  path refuses a module-managed type as a whole:
  `lib/letflow/entities/managed_types.ex::check_record_write` and
  `lib/letflow/entities/record_access.ex::write` (answer `:managed`). Only a module's own code
  (an `Owner`) writes such a record.
- **F-550-2.** 0067 D1 step 1 excludes a type whose write class is not tenant-writable. Every
  module-stamped type has the class `managed`
  (`lib/letflow/entities/definitions.ex::write_class_for`, and the backfill of
  `priv/repo/migrations/20261023100001_add_write_class_to_entity_definitions.exs`). The rule
  therefore excludes every type the layer exists for.

What is built today: the layer's table and its definition write path
(`lib/letflow/entities/type_extensions.ex`). No merge into record validation (slice I3) and no
read surface (slice I4) exist, so no `x_` value can be stored by anyone.

## 2. Recommendation

Add **one narrow write path that can change `x_` keys and nothing else**. Leave the generic
create, update and delete routes and `check_record_write/3` as they are: they keep refusing a
managed type. The generic import route keeps writing a managed type that has a registered import
function, through that function
(`lib/letflow/routers/entities/record_import.ex::managed_import`, decision 0077 D5); it gains the
`x_` refusal of section 5.3. And make every module write carry the stored `x_` values through
untouched.

## 3. The values route

`PUT /api/v1/entities/records/:entity_type/:record_id/extension-values`

Body: `{"extension_values": {"x_...": value}, "expected_last_event_global_seq": n,
"idempotency_key": "..."}`. All three are required.

- It acts on an **existing** record only. It never creates and never deletes a record.
- `extension_values` **replaces** the set of active `x_` values of the record. A key left out is
  cleared (a field with a default gets the default; a required field is never empty). The client
  sends back every active `x_` value it loaded. Keys the caller may not read are the exception:
  they are carried from the stored record as they are, and no default is applied to them.
- Module keys are **taken from the stored record, byte for byte**. The request cannot name them.
- Retired `x_` values are carried unchanged. A retired key in the body is dropped (0067 D3).

### 3.1 Refusals (the D4 refusals of 0067 stay)

| Case | Answer |
|---|---|
| Type unknown, not module-managed, denied to the caller, not extensible (section 6), or its module not available to the tenant; record unknown, deleted, of another type or outside the caller's scope | one uniform `404`, same bytes (INV-5) |
| Body key without the `x_` prefix | `422 invalid_extension_key` |
| Body key equal to a field of the module definition | `422 extension_key_reserved` |
| `x_` key that no layer row declares | `422 record_payload_invalid` |
| Value against its spec fails, or a string holds a zero byte | `422 record_payload_invalid` |
| A violation on a carried restricted key, or one that names no key | the constant `403` of `:preserved_value_invalid`, no field name (INV-2) |
| Caller names a field restricted for them | `403` (INV-2) |
| The type is write-restricted and the caller has no write grant | `403` |
| The record changed since `expected_last_event_global_seq` | the version conflict of the ordinary update |

The order is fixed: permission, then type and record visibility (`404`), then body shape and
keys. A malformed body against a hidden type answers the same as against an unknown one.

"Module not available" means whatever gate the module's own routes apply (not installed,
uninstalled, or not yet upgraded); the slice names the function and tests it.

### 3.2 What the write does

It goes through the shared pipeline of `lib/letflow/entities/records.ex`: one
`ENTITY_RECORD_UPDATED` event with the whole document, the latest row, the promoted columns, the
actor from the server's principal. It is a new function of that module, not a new `authority`
value on the existing ones, and it builds the stored document itself:
`stored module keys + stored retired x_ keys + submitted active x_ keys`. There is therefore no
argument through which a module key could be passed in.

- **Only the `x_` portion is validated.** The module portion is carried verbatim and not
  re-validated, so a module upgrade can never make this route fail for a reason the tenant
  cannot fix. All active `x_` values are validated, so 0067 OP-7 (fail the update after
  tightening) holds here.
- **A restricted value is never named.** A carried restricted value may no longer validate, or a
  required restricted field may be absent. The answer then follows the ordinary update path
  (`lib/letflow/entities/records.ex::validate_merged`): if any violation names a restricted key,
  or names no key, the whole request answers the constant `:preserved_value_invalid` refusal,
  even when other violations exist. Such a caller cannot repair the record; a caller who may
  write that field can, in one request. A caller with no restricted key gets the ordinary `422`.
- **Size.** The `x_` portion has its own byte cap (section 9, C4), checked before any
  per-character work.
- **Replay.** The same idempotency key compares the **whole active `x_` set the request would
  produce** (submitted keys, defaults, and keys left out as absent) with the active `x_` set of
  the original event. A retry that leaves a key out is therefore a different request and answers
  `idempotency_key_reuse`. Module keys, retired `x_` keys and keys restricted for the caller are
  not compared. If the tenant's layer or the caller's restrictions changed between the call and
  the retry, the retry may answer key reuse; the client reloads the record.
- **Scope** (0051). The stored record's scope column must be in the caller's node set. No value
  can move a record, because the scope column is a module key.

## 4. The module's invariants

| Invariant | How it holds |
|---|---|
| Module fields change only through module code | The values route takes them from the stored record; generic routes stay refused. |
| Module keys never start with `x_` | 0067 R0. **Built in slice I6**: rule 23 of `Letflow.Modules.Catalog.validate/2` refuses a module whose pack names an `x_` field or validation key. |
| A module write is never blocked by the tenant layer | Section 5. |
| A module write never destroys tenant values | Section 5. |
| Append-only types cannot be corrected | They are not extensible (section 6). |
| A module state that freezes a record (posted, approved, closed) | Module keys cannot change. `x_` values freeze with the record too (section 9, C2); a document type stays closed until its module gives the predicate (section 6.1). |

One cost stays: a tenant's `x_` edit raises the record's version. A module write that pins a
version it read earlier (for example a handler write,
`lib/letflow/entities/handler_writes.ex`) then gets a version conflict. The slice tests this and
shows that the step can be retried. It is not hidden from the tenant. A module write that pins
no version is not refused: section 5 makes it carry the new values.

## 5. Module writes carry `x_` values (rules inside `Records`)

Module code replaces the whole document, and the record schema refuses unknown keys. Without a
rule, the next module update either fails or deletes the tenant's values. One module writer
already rebuilds the document from the keys of the **module** definition only
(`lib/letflow/modules/assets/cards.ex::stored_fields`), so it would delete them.

The rules apply once in `Records` to every write with an `Owner` authority (single commands,
the upsert and the handler writes through `command_multi/3`), not in each module.

### 5.1 The values come from the locked row, inside the transaction

For an `Owner` write, `Records` **drops every `x_` key from the supplied document first**: before
the pre-transaction validation and size check, before the scope checks and before the upsert
comparison. It also takes `x_` names out of `preserve_keys`, which may hold restricted ones. This
matters because callers send stored documents back (a handler update sends
`Map.merge(row.field_values, set)`, `lib/letflow/entities/handler_writes.ex::build_update`), and
the module definition refuses unknown keys. Only the module's portion is validated.

1. **Update:** the written document is that module portion plus the `x_` keys of the record row
   **as locked `FOR UPDATE` inside the write transaction**. Module code cannot set, change or
   clear one.
2. **Create:** an active `x_` field with a default gets the default. No other `x_` key is set.
3. **No tenant validation applies** to these writes. A tenant tightening a field can never stop
   a posting or an approval.
4. **Size:** the module's own cap is measured without the `x_` portion, on both the new and the
   stored document.
5. **Delete:** the event and the latest row of a module delete take the `x_` keys of the locked
   row too. A delete also reads the record before the transaction
   (`lib/letflow/entities/records.ex::delete_record`), so without this an unpinned delete that
   races a values write would store the old values on the deleted record.

A module that copies a record into a **new** one (a new version, a duplicate) does not copy its
`x_` values: rule 2 applies to the new record.

Reading the values before the transaction is not enough. `update_record/4` reads the record
before it, and re-checks the version only when the caller pinned one or preserves keys
(`lib/letflow/entities/records.ex::pin_expected`). Many module writes pin nothing
(`lib/letflow/modules/assets/cards.ex::update_doc`), so a values write committed in between
would be overwritten by the old values.

So the document is **completed inside the transaction**. The event payload is built before it
today (`lib/letflow/event_store.ex::append_multi`), so that function gains an optional
payload-completion step, used only by `Records`:

- it runs after the type's sequence lock and the idempotency claim, and before the event is
  inserted. All record writes of one type serialise on that lock, the values route included;
- it locks the record row `FOR UPDATE` (the lock order `check_record_version` uses today) and
  puts the row's `x_` keys into `field_values`;
- the completed document is the one stored everywhere: the event, the oversized-payload store
  (whether it is needed is decided from the completed size), the latest row and the promoted
  columns;
- it adds no version check, so an unpinned module write does not start to fail. A row that is
  absent at this point is the existing concurrent-rebuild conflict of `check_record_version`.

The values route is safe in the other direction because it always pins the version: a module
write committed after its read gives a conflict.

The module-upgrade writer (`lib/letflow/module_upgrade/writer.ex::append`) already builds its
document by merging into the locked row, so it keeps `x_` values without a change.

### 5.2 Replay and re-import ignore `x_` keys

A module does not own the `x_` portion, so it takes no part in comparing module requests.

- **Single-command replay:** for an `Owner` write, `x_` keys are dropped from **both** sides of
  the request match (`lib/letflow/entities/records.ex::request_fingerprint`), as derived fields
  are today. A tenant edit between a module write and its retry still returns the original.
- **Handler write lines (`command_multi/3`):** a repeated key is already an idempotency conflict
  whatever the document holds, and it fails before the completion step. Nothing changes.
- **Upsert (`lib/letflow/entities/records.ex::upsert_existing`):** the `:unchanged` comparison
  of an `Owner` upsert drops the `x_` keys from both sides. A re-import of an unchanged row
  writes no event, no new version and no audit entry, whatever `x_` values the record holds.
- A module's own replay comparison that names its keys is unaffected. One that compares two
  whole documents must drop `x_` keys; slice I3 looks for such comparisons.

The tenant's own writes on unmanaged types keep comparing the whole document.

### 5.3 Outside input that names an `x_` key

An echoed value and an attempted change look alike. Several clients send a whole stored document
back: the exam question editor spreads the loaded values into its PUT
(`web/src/modules/exam/questionEditorModel.ts::buildQuestionFields` and `buildOptionFields`), and
record reads return `x_` values, retired ones included. Refusing every `x_` key would break such
a screen as soon as a tenant filled one field. So:

- **Module routes that take a record document:** an `x_` key in it is **dropped**, by the rule
  of 5.1. It is not refused and it changes nothing; the stored value stays, active or retired.
  No client needs a change for this. The key allow-list of a module write path must not refuse an
  `x_` key, and ONE predicate says so for every path that keeps its own allow-list:
  `Letflow.Entities.ImportRow.extension_key?/1`. The shared allow-list of the module record
  create and update paths (`lib/letflow/entities/import_row.ex::check_keys/2`) asks it, and so
  does every module that keeps a private one (the locations tree, the maintenance classes and
  meters, the HR signers, the MES recipe route). The document the module writes never carries the
  key (5.1). The route's own restricted-field check still runs on the body as sent. The cost: a
  client that meant to change a value through a module route gets success and an unchanged value,
  which the returned record shows. The values route of section 3 is the only way to change it.
  Refusing only a *changed* value is rejected: it needs a comparison with the stored record, which
  refuses a stale echo and tells a caller whether a guess matched a value.
- **Imports** are explicit columns or rows written by a person, not an echo, so they **refuse an
  `x_` column or key by name** (section 9, C3). This covers the generic import route for a managed
  type with a registered import function (JSON rows, CSV and XLSX; the refusal sits in the core
  half, `lib/letflow/entities/managed_import.ex`, before the module's function is called, and the
  route renders it as `extension_key_refused` with the column in `header`) and
  every module's own file import (its file columns are checked by
  `lib/letflow/entities/import_row.ex::check_cells/3`, which refuses an unknown column).
  Rows without one import as today and keep the stored `x_`
  values. A file exported from records that hold `x_` values needs those columns removed first.
- **Handler writes:** an `x_` key that a process definition or a step's input names, in a `set`
  or in a create document, is refused by name (`{:extension_key_refused, key}`). The stored keys a
  handler update merges in are never refused: the merge happens below the check and 5.1 drops them
  from the document the module writes. A create document that the module's own handler code
  builds from a stored record would carry the stored `x_` keys, and the check cannot tell that
  copy from a step input that names an `x_` key: both arrive as the same map. No handler of an
  open type copies a stored record today, so the refusal is the safe side of the ambiguity (the
  write fails loudly instead of dropping the key silently).

These rules change 0067 D3: "a record whose untouched `x_` value no longer validates fails its
next update" holds for the tenant's own route, not for module writes, and on a module type a
module route takes a retired value from the stored record, whatever the body says. They also add to 0067 D2 that
`command_multi/3` and the completion step are merge sites.

## 6. F-550-2: which types are extensible

Replace step 1 of 0067 D1 with:

> **Step 1, always excluded:** a type with `append_only: true`.
>
> **Step 2:** every other module-managed type with an active definition is extensible unless its
> module's manifest lists it in `:non_extensible_entity_types` (0067 OP-1 is settled by owner
> choice C2: opt-OUT).

The write-class clause is removed. It answers "may a process step write this type"
(`lib/letflow/entities/process_writable.ex::writable?`), which says nothing about a tenant's own
fields, and module types all carry the one value `managed`. The two reasons 0067 gave for it are
answered: module code cannot fill an `x_` field, and now the tenant can, through section 3.

This is what the built check does today (`TypeExtensions` requires `managed_by` and refuses
append-only), plus the closure of section 6.1, **built in slice I6** as the optional manifest key
`:non_extensible_entity_types` (rule 22 of `Letflow.Modules.Catalog.validate/2`): the names of the
module's own types that a tenant may not extend. A type on that list is not extensible; every other
managed type of the module is. `TypeExtensions` refuses a closed type with the same uniform
`:not_found` as every other closed type, so a caller cannot tell a closed type from an unknown one.

### 6.1 What is closed (owner choice C2, 2 January 2027)

The owner froze `x_` values with the record (C2), and the freeze predicate is per module: a module
says which state of its document freezes the values. Until a module gives that predicate, its
document types stay closed. The list is therefore the module's own, and **slice I6 sets it for
every platform module**:

- a type that carries a lifecycle is closed: it has a `status` or `state` field, a lifecycle stamp
  (`closed_at`, `approved_at`, `signed_at`, `issued_at`, `released_at`, `submitted_at`,
  `archived_at`, `cancelled_at`, `posted_at`, `decided_at`, `sheet_signed_at`,
  `freeze_started_at`), or a `document_id`;
- every part of such a type is closed with it: its lines (`header_id`), its scopes, its members,
  its entries, its posting marks, its signatures, its logs;
- master data stays open: a catalogue, a card, a unit, a position, a location, a meter, a reading,
  a tag, a category.

So `stock` closes all its twenty-nine types, `assets` closes every type but `assets_card`, `hr`
closes every type but `hr_company_signer`, `exam` closes every type but `category` and `tag`,
`codes` closes all three, `mes_core` closes every type but `mes_recipe`, `maintenance` closes its
request and its order, and `catalog_items`, `locations` and `org` close nothing: they manage no
document.

A module opens a type by taking it out of that list, and it may do so only together with the
freeze predicate (slice I2b). The check that keeps the list honest walks the registered modules and
reads their own packs: a managed type that carries a lifecycle must be closed
(`test/letflow/modules/catalog_extensible_test.exs`).

A tenant that already holds `x_` fields on a type that this slice closes loses them from the
layer: `list` and `retire` answer the same uniform `:not_found` as for an unknown type, because
the refusal comes before the access check. Nothing is deleted; the rows stay in the tenant's
schema. auto-CD deploys `main` to QA, so a QA tenant that holds such rows sees them disappear from
the list. The platform writes no default of a closed type either: the defaults a module create
applies come from the ACTIVE rows of an EXTENSIBLE type only (5.1 rule 2).

## 7. Permission

A new tenant-scope permission: **`EntitiesExtensionValuesWrite`**. It is separate from
`EntitiesExtensionsManage`, which adds and retires the fields: filling a field is everyday work,
changing the type is administration.

- It gates the values route only. It gives no read, no generic write and no module action.
- The caller must also pass the read check of the type, the record scope and the field
  restrictions (section 3.1).
- Default holder in this design: TENANT_ADMIN, and PLATFORM_ADMIN in the platform tenant only.
  Never granted to a tenant user as PLATFORM_ADMIN.
- Who else holds it is the owner's choice (section 9, C1).

Reading needs no new permission: `x_` values are read and redacted like other fields (0067 D5).

## 8. Slices and tests

Order: I6 (catalog flag and `x_` key rule, **built**), then I3 (merge, including section 5,
**built**), then the values route (new slice **I2b**), then I4 (read surface).

I3 and I2b must at least test:

- a module update on a record with `x_` values keeps them byte for byte, including
  `assets_card`;
- the race: a values write committed between a module's read and its unpinned update survives,
  for a single command and for a `command_multi/3` line;
- an unpinned module delete that races a values write stores the new values;
- an exam question holding an active and a retired `x_` value is edited through the module
  route with the whole loaded document: it saves, both values are unchanged, and a changed `x_`
  value in the body is ignored;
- a handler update of a record with `x_` values passes validation and keeps them;
- a module write retried with the same key after a tenant `x_` edit returns the original;
- a re-import of an unchanged row that holds `x_` values is `:unchanged` and writes nothing;
- every module route that takes a record document drops an `x_` key in it, walked from the
  routers, not from a list; each module import and a handler `set` refuse one by name;
- a replay of the values route that leaves a key out answers key reuse;
- a tightened required `x_` field does not stop a module posting;
- the values route cannot change a module key, by body or by idempotency replay;
- each row of section 3.1; another tenant's record and an out-of-scope record answer the same
  bytes as an unknown one (INV-1, INV-10);
- a role without the permission gets `403`, on every route of the slice;
- a restricted `x_` value is neither returned nor lost on write (INV-2);
- a caller who may not read `x_a` writes only `x_b` while `x_a` no longer validates, or is
  required and absent (with and without a default): the constant `403`, no field name; the same
  with an invalid `x_b` added;
- the generic create, update and delete routes still refuse the managed type; the generic import
  route still writes a managed type with a registered import function, refuses an `x_` column or
  row by name, and keeps stored `x_` values for a row without one.

I3 also needs the spec checks the review asked for before any default is applied: a size bound,
no zero byte (F-609-1, F-609-2), and a default that satisfies its own bounds and enum.

### 8.1 What slice I3 covers of the list above

Built and tested in slice I3 (`test/letflow/entities/records_extension_values_test.exs`,
`test/letflow/entities/type_extensions_test.exs`, `test/letflow/entities/import_row_test.exs`,
`test/letflow/modules/assets/cards_test.exs`, `test/letflow/modules/hr/hiring_test.exs`,
`test/letflow/modules/hr/signers_test.exs`, `test/letflow/modules/locations/tree_write_test.exs`,
`test/letflow/modules/maintenance/classes_router_test.exs`,
`test/letflow/modules/maintenance/meters_router_test.exs`,
`test/letflow/modules/mes_core/recipes_routes_test.exs`):

- a module update keeps the `x_` values byte for byte (the fixture module and `assets_card`);
- a `command_multi/3` line keeps the values that were committed after the line was built (the
  race of 5.1), and a line that carries the stored `x_` keys (the shape a handler update sends)
  passes the validation of the module definition and keeps them;
- an `x_` key of the body is dropped, the stored value stays;
- a module create applies the default of an ACTIVE row of an EXTENSIBLE type, and none of a
  retired row, of a CLOSED type or of an append-only type; a row whose own default breaks its own
  bounds is not applied at all;
- a module write is not blocked by an `x_` value that no longer validates;
- a module write retried with the same key after a tenant edit returns the original;
- a re-import of an unchanged row that holds `x_` values is `:unchanged` and writes nothing, and
  an upsert whose body carries an `x_` key drops it and keeps the stored value;
- a managed import refuses an `x_` column or key by name (nothing written), a row without one
  reaches the module's own function and keeps the stored `x_` values;
- a module route drops an `x_` key of the body: the EXTENSIBLE types of every module whose write
  path keeps its own key allow-list (`assets_card`, `location_node`, `maintenance_class`,
  `maintenance_meter`, `hr_company_signer`, `mes_recipe`) are covered;
- a handler create document and a handler `set` that name an `x_` key are refused by name;
- a save of the same HR contract over a record that holds a tenant value writes no second event;
- a spec whose own bounds contradict each other, and a default that breaks its own bounds, are
  refused.

The write path of every EXTENSIBLE type of every module was swept (the manifest of the module
names the closed types), and the paths that take a record document are the ones above: the other
paths are action bodies (a status, a reason, a move), which carry no record document.

Left to the slices that follow: the values route and the read surface (I2b, I4), the freeze
predicate, the `x_` byte cap of section 9 C4, and the races that need a second connection (the
unpinned delete of 5.1 rule 5 is covered by the contract of the rule, not by a forced
interleaving).

Module read views return record documents, so I4 covers them too: a restricted `x_` value is
redacted there as anywhere else (0067 D5).

A screen for editing the values is not designed here.

## 9. The owner's choices (2 January 2027)

The owner took every recommendation of this table ("all as recommended", relayed by the PM on
2 January 2027). The choices are settled; the rows keep their options so the decision is readable.

| # | Choice | Options | Proposed | Decided |
|---|---|---|---|---|
| C1 | Who may fill `x_` values | TENANT_ADMIN only / also assignable to tenant-defined roles (0088) / whoever may write that module's records | TENANT_ADMIN, assignable to tenant-defined roles | **The proposed option.** A new tenant-scope permission `EntitiesExtensionValuesWrite`, held by TENANT_ADMIN (and PLATFORM_ADMIN in the platform tenant only) and assignable to a tenant-defined role. It gates the values route only. Built with the route (slice I2b). |
| C2 | `x_` values on a posted, approved or closed record | always editable / frozen with the record (each module says when) | frozen; needs a per-module predicate, so until a module gives one its document types stay closed | **The proposed option.** A module gives the predicate; a module that gives none keeps its document types closed. The closure mechanism is the catalog flag of section 6, built in slice I6 as the manifest key `:non_extensible_entity_types`: the list of every platform module is set in that slice (section 6.1), so a document type is closed today, and it opens when its module gives the freeze predicate with the values route (slice I2b). |
| C3 | `x_` columns in a managed import | refused by name / imported by the same rules as section 3 | refused in the first release | **The proposed option.** An `x_` column or key is refused by name in a managed import (section 5.3). Built with the merge (slice I3, **built**). |
| C4 | Byte cap of the `x_` portion of one record | a number | 64 KiB in total | **The proposed option.** 64 KiB in total, checked before any per-character work. Built with the values route (slice I2b). |

0067's own open points (OP-1 to OP-9) stay as they are. OP-1 is settled by the flag of section 6:
opt-OUT. The list of closed types of every platform module is set with that flag (section 6.1).

## 10. Options rejected

- **Let the generic update route accept a body that changes only `x_` keys.** It puts the
  decision "is this only `x_`" behind a route that is closed for managed types today, and one
  mistake in the comparison opens module fields.
- **Each module's own routes accept `x_` values.** The same work in every module, and one that
  forgets it loses data.
- **A separate table of values.** It keeps module records untouched, but replaces 0067 D2 and
  needs its own history, redaction, export and deletion rules.
- **Give the tenant an `Owner` authority.** It would open every field of the type.

## 11. Also found, not changed here

0067 D6 says the pre-write script sees `x_` fields. A managed type is never hooked
(`lib/letflow/entities/write_hook.ex::lookup`), so on module types there is no such script.

The values route emits the ordinary update event. Whether any trigger or event consumer reacts
to it on a managed type was not checked; slice I2b checks it.

## 12. What this changes in 0067, if accepted

D1 step 1 (section 6); D3, the tightening rule for module writes and the dropped echo on
module types (section 5); the D2 merge
sites, the replay match and the upsert comparison (section 5); the sentence under "Consistency
with earlier records" that routes the values through the ordinary record write path (section
3); the list of implementation slices (section 8). The event store gains the payload-completion
step (section 5.1). 0067 is not edited by this document.

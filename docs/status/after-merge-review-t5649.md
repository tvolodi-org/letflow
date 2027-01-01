# After-merge review: tenant-isolation and purge requirements (T-5649)

Date: 2027-01-01 (UTC). Reviewed tree: `origin/main` at `22ca27ae4`, merged into the task
branch. Reviewer: the team's AI agent on task T-5649. The verdicts below answer the
REVIEWER and SECURITY-REVIEWER questions after the merge. They are not an owner
confirmation and they ratify no decision record. No finding is fixed here.

## Verdicts

| Requirement | Subject | REVIEWER | SECURITY-REVIEWER | Register |
|---|---|---|---|---|
| REQ-509 | decision 0074, document purge | PASS_WITH_FINDINGS | PASS_WITH_FINDINGS | stays open |
| REQ-546 | two `:self_service` definition reads | PASS | PASS | `done` |
| REQ-550 | decision 0067, tenant `x_` layer | FAIL | PASS | stays open |
| REQ-562 | decision 0069, solution overrides | PASS_WITH_FINDINGS | PASS_WITH_FINDINGS | stays open |
| REQ-566 | decision 0070, tenant-owned types | PASS_WITH_FINDINGS | PASS_WITH_FINDINGS | stays open |
| REQ-609 | `x_` layer write path (slice I2) | PASS_WITH_FINDINGS | FAIL | stays open |

The Sign-off sections of 0067, 0069, 0070 and 0074 are not edited: each record has a
finding that should be settled before anybody signs it.

What the merged pull requests recorded before this review: #3451, #3213, #3234 and #3235
carry a REVIEWER line and (for the four records) `SECURITY-REVIEWER: N/A`; #3193 and #3522
carry no verdict line at all.

## Tests run for this review

Through `project/scripts/lf.sh test`, on the reviewed tree:

- `test/letflow/routers/entity_type_extensions_test.exs`: 15 passed.
- `test/letflow/entities/type_extensions_test.exs`: 17 passed.
- `test/letflow/scope_enforcement_on_e2e_test.exs`: 16 passed.
- `test/letflow/api/route_scope_walk_test.exs`: 25 passed.
- `test/letflow/documents/purge_guards_test.exs`: 11 passed.
- `test/letflow/migrations/purge_requests_migration_test.exs`: 4 passed.
- One run of seven files, 95 passed: `route_scope_resolver`, `route_scope_self_service`,
  `route_scope_on_flip_blocker`, `tasks_route_classes`, `entity_type_extension`,
  `type_extensions_race`, `entities_managed_by`.

Not run: the tests of the built slices of 0069 and 0070 (their run was cut off with no
result), and `scope_shadow`, `authz_deny_log`, `tenant_auditor_routes`,
`gh2747_cursor_tail_http`. The code of those slices was read only where a finding names it.

## REQ-509: decision 0074 (document purge)

### Decision 0074 in plain words (to read before any ratification)

**What it decides.** A single old version of a numbered document can be deleted for good.
By default nothing is ever deleted: each document type keeps its versions forever unless
somebody sets a retention period and the action "purge" for it. "Archive" is dropped: the
setting stays accepted and does nothing.

**Who may purge what.**
- Only a holder of the permission `DocumentsPurge`: in a customer tenant that is the tenant
  administrator. The platform administrator holds it only inside the platform tenant.
- Two different people are needed: one asks, another approves. The approval works once, for
  one version, and expires (a proposed 72 hours). A company with one administrator cannot
  purge at all.
- Only a replaced or cancelled version, past its retention period and with no legal hold.
- Never: the current version, a version named as the successor of another, a version
  registered in an external system, and the document itself (its number is never reused).

**What cannot be undone.** The deleted version and its file are gone; the product offers no
restore. The file is kept if something else still uses the same bytes. The request, the two
names and the audit entries remain, but they hold identifiers and hashes, not the content.
The record says nothing about copies in database backups.

**What exists today.** Only the database table and its delete guards (REQ-603 part A). There
is no permission, no screen, no route and no purge function, so nobody can purge anything
through the product.

**Open points for the owner** (record, "Open owner questions", Q1 to Q8; also listed as
O-22 in the owner's decision list): the approval time limit; the list of reasons; the legal
minimum retention per document type; who approves in a switched-off tenant; whether the
whole-tenant purge must respect a legal hold; whether "archive" stays selectable; whether
abandoned drafts are ever purged; one-administrator companies. Added by this review:
backups, and the findings below.

### Evidence

- Criteria 2 to 12: present in the record (P2 to P12, "Open owner questions").
- Criterion 13: commit `31c5aae15` changes that one file.
- Criterion 1: not met. Status reads PROPOSED, REVIEWER and ratification read pending.
- Part A (`priv/repo/migrations/20261105500001_create_purge_requests_and_delete_guards.exs`)
  matches P2 and P6: two-person CHECK, refusal of a pre-approved insert, set-once updates,
  no delete or truncate of requests, the request read from the schema of the guarded table
  (no cross-tenant authorisation). Its two declared deviations (hex decoded to bytes, an
  extra status guard) are no weaker than the record.

### Findings

- **F-509-1 (major): the shared-bytes list of P5 is out of date.** The table
  `procurement_attachments`
  (`priv/repo/migrations/20261104400001_create_procurement_attachments.exs`) references
  `repository_artifacts` and is not among the three tables P5 counts. Its foreign key is
  `ON DELETE RESTRICT`, so no bytes would be lost, but where such a row uses the same bytes,
  a purge built from the record would fail with a database error instead of keeping the file. The guard test the record asks for
  (P-S4) searches for `references(:repository_artifacts`; this migration is raw SQL
  (`REFERENCES "#{schema}".repository_artifacts`), so that search would miss it. Its rows
  also carry a `version_no` with no foreign key to the version, so after a purge they would
  point at a version that is gone (read from the migration, not demonstrated).
- **F-509-2 (minor, history): REQ-603 part A was merged before ratification,** against
  criterion 1 (commit `777dd2442`).
- **Note (read, not demonstrated):** P4 and P5 name no lock that serialises the reference
  count with another transaction writing the same `artefact_hash`, which has no foreign key
  from `document_versions`. Settle it in the design of part B.

## REQ-546: definition reads become `:self_service`

Verdict: PASS. No finding.

- The two entries with rulings SEC-525-R02 and SEC-525-R03 are in
  `lib/letflow/api/route_scope.ex`; the two declarations are in
  `lib/letflow/routers/definitions.ex`; export, validate, delta and writes keep their class.
- INV-1: both reads go through the tenant prefix of the authenticated caller
  (`lib/letflow/definitions.ex::get_by_id`, `::get_active_by_name`).
- INV-5, INV-10: `test/letflow/scope_enforcement_on_e2e_test.exs` compares an absent id
  with another tenant's id and the 403 of a role without `DefinitionsRead`.
- INV-2: definitions carry no entity, task or instance data.
- History that cannot be rewritten: #3193 says `Closes #3169` and carries no verdict. This
  file and the pull request that adds it (`Refs #2535`) are the record of the verdicts.
- Note: the by-id read later gained `variable_schemas` (declared variable names and
  schemas), so a scoped holder now sees more than SEC-525-R02 ruled on. It is tenant-level
  definition metadata; no action asked.

## REQ-550: decision 0067 (tenant `x_` layer)

The isolation rules (own tenant-schema table, uniform 404, own permission, redaction by key
name) hold. The record cannot be built as written:

- **F-550-1 (major): tenants cannot write the values the layer adds.** D1 makes only
  module-managed types extensible. Under "Consistency with earlier records" the record says
  the values are written through the ordinary record write path under the tenant's own
  permissions. That path refuses a module-managed type as a whole:
  `lib/letflow/entities/managed_types.ex::check_record_write` and
  `lib/letflow/entities/record_access.ex` (`:managed`). Only module code or a managed import
  can write such a record. The owner or the next record must say how an `x_` value gets in.
- **F-550-2 (major): D1 step 1 excludes every extensible type.** It always excludes a type
  whose write class is not tenant-writable, and a module-stamped type gets class `managed`
  (`lib/letflow/entities/process_writable.ex`, "Type classification"). REQ-609 noticed this
  and left the rule out (its first open question).

Criteria 1 to 9 are present in the record. Criterion 10 (verdicts in Sign-off) stays open.

## REQ-562: decision 0069 (solution overrides)

Criteria 1 to 8 are present. Override routes take the tenant from the caller's session and
writes need `SolutionOverridesManage`.

- **F-562-1 (major): D1 and D7 contradict each other for a version that is not semver.**
  D1(3) says apply refuses; D7 says the refusals apply only when both versions are semver.
  The code follows D7 (`lib/letflow/definitions/solution_pack.ex::check_target_version`).
  REQ-573 names this and leaves it to the owner; the record was not updated.
- **F-562-2 (major): the downgrade refusal of D1 does not hold after an update.**
  `installed_version` is written only at install, so after an update from 1.0.0 to 2.0.0,
  version 1.5.0 is accepted. Stated as a known limit in `check_target_version` and in
  REQ-573 (its open question on where to record the version).
- **F-562-3 (minor): D6 and criterion 6 say each override row carries `tenant_id`;** the
  built table has none, citing decision 0006 D2
  (`priv/repo/migrations/20261029100001_create_solution_pack_overrides.exs`). Isolation by
  schema holds; the record's sentence is wrong.

## REQ-566: decision 0070 (tenant-owned types)

Criteria 1 to 8 are present (D6 gives no separate reasons and sources lines).

- **F-566-1 (minor): D1 says every new table carries `tenant_id` in each row;** the tables
  of slices A and B have none, as decision 0006 D2 rules
  (`priv/repo/migrations/20261105100001_create_entity_type_write_access_tables.exs`,
  `priv/repo/migrations/20261105200001_create_entity_scope_declarations.exs`), and the
  record's own "Slice A built" note says so. D1 and criterion 2 must be corrected before a
  signature. `docs/agents/instructions/security-invariants.md` (INV-1 history paragraph)
  still says the column is kept and is the likely source of the sentence.
- Note: the record's question Q4 was built on its recommended default with no written owner
  answer.

## REQ-609: the `x_` write path (slice I2)

Criteria 1 to 9 hold as far as the tests above show them: the refusals and their order, the
uniform 404, the cap of 50 with its lock, TENANT_ADMIN only, audit in the same
transaction, cross-tenant tests. Criterion 10 is not met: #3522 has no verdict and says
`Closes`, not `Refs`.

Findings, reproduced with a temporary router test that was removed afterwards. Only a
holder of `:EntitiesExtensionsManage` reaches them, in their own tenant.

- **F-609-1 (major, INV-8): a zero byte crashes two routes.**
  `GET /entity-type-extensions?entity_type=%00` raises out of the router, and `POST /` with
  a spec `default` of one zero byte answers 500. Neither string is checked before it reaches
  PostgreSQL (`lib/letflow/entities/type_extensions.ex::list_extensions`,
  `::validate_spec`).
- **F-609-2 (major): the spec has no size bound.** An enum with 100,000 values is accepted
  (201, about 2 MB answered), stored, and copied into the audit entry. The cap of 50 rows
  bounds the number of rows, not their size (`::validate_spec`).
- Note for slice I3: `min` 10 with `max` 1 and a required `default` of 0 is accepted; once
  defaults are applied, such a field would make every write fail.

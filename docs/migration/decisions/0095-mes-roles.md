# 0095 -- The four roles of the plant: MES_OPERATOR, MES_SHIFT_LEAD, MES_QC_ANALYST, MES_QA_RELEASER

Status: accepted (owner GO for MES phase 1, plan row M10; PM portfolio DECISIONS D-290, 2026-12-23).
Amends 0046 D10 ("the role set stays closed") for exactly four names. Documents only: this record
changes no code, no role list, no permission and no realm file; the build is plan task M10
(REQ-936).

The number 0095 was the next free one on origin/main at T-5144 (0094 is the highest in
`docs/migration/decisions/`; no open branch carries a 0095 file).

## Context

The platform role set is closed: a module cannot create a role (0046 D10). The amendment of
15 Dec 2026 keeps it closed and adds the tenant's own named permission bundles (custom roles);
it does not open the platform set. Two decisions have opened the platform set so far, one name
at a time and each in its own record: CANDIDATE through the addendum of 0013, and STOREKEEPER
through 0081 (owner decision D-093). MES phase 1 needs four more names, and the owner gave the
GO for MES phase 1; the plan row that carries them is M10 of
`docs/design/mes/13-phase1-plan.md`
("Roles: operator, shift lead, QC analyst, QA releaser (permission grants, `docs/roles.md`)"),
and the PM recorded it as portfolio DECISIONS D-290.

The four cannot be tenant-defined custom roles. A custom role may carry only the closed list of
grantable permissions (`lib/letflow/api/authorization.ex`, the `grantable_custom/0` function):
what a registered module declares as `restricted` in its access file, and the core overlay
grants. The permissions the four roles need are ordinary module permissions, not restricted ones
(REQ-936 criterion 4 and 5: the `mes_core` permissions are declared in the module manifest, and
`StockPost`, `StockRead` and `CatalogLotQuality` stay ordinary), so no custom role can carry
them. A restricted permission is held by NOBODY at the start, the two administrator catch-alls
included (`core_role_allows?/2` excludes a restricted permission from both). REQ-936 keeps the
tenant administrator's access exactly as it is by choosing the platform roles instead.

The four are the roles of the plant floor; their grants reach three modules (the `mes_core`
permissions and three permissions of other modules, REQ-936 criterion 2 and 4). The closed set
is the platform's list of built-in roles, so opening it is the owner's decision and nothing
else: a module never opens it.

## Decision

**D1. The closed set opens to exactly four names.** `MES_OPERATOR`, `MES_SHIFT_LEAD`,
`MES_QC_ANALYST` and `MES_QA_RELEASER` are added to the platform role set, at the end of the
list of `Letflow.Api.Authorization.roles/0`. Their display names are exactly "operator",
"shift lead", "QC analyst" and "QA releaser" (REQ-936, the description and criterion 1(a)). The
role keys follow the naming of `docs/roles.md`, whose built-in role names are the atoms of that
list. No other name is opened by this record, and no fifth name: a fifth role needs its own
amendment, in this style, with the owner's decision named in it.

**D2. Access only through roles and permissions.** A holder of one of the four roles gets its
rights from the role and the permissions of the role, and from nothing else (portfolio DECISIONS
D-279 of 2026-12-14: access follows the normal role model, no special list). There is no
parallel mechanism: no officers list, no named-user list, no name-based or user-based exception,
no side table of people beside the roles. The four are built-in platform roles, bound to people
or to groups through the ordinary role registry, exactly like every other built-in role.

**D3. The grants are the ones of REQ-936 (plan row M10).** Which permission each of the four
holds is decided by REQ-936 criterion 2 (the role x permission matrix) and carried into the
`role_grants` maps of the modules that own the permissions. This record does not restate that
matrix: the grants live in REQ-936 and in the manifests, and a second copy here would be a third
place to keep in step. The grants are additive; the two administrator catch-alls keep every
tenant-scope permission they hold today.

**D4. Production realm roles only on the owner's go.** The four names must exist in an identity
provider realm before a person can hold them there. The QA realm roles are created by infra
after the M10 merge; the PRODUCTION realm roles are created only on the owner's go (portfolio
DECISIONS D-290). No realm of a production tenant is touched by this record or by the build.

**D5. The closed set stays closed for every other name.** A module still cannot create a role
(0046 D10 stands). Only an owner decision opens the set, and only by a record like this one.

## Consequences

The platform role set grows from nine names to thirteen when the M10 build lands. REQ-936
criterion 1 lists every place that list is written down and every place that must move with it
(the role list of the authorization module, the role charter, the platform realm, the tenant
realm template, the SPA mirror and the pins of the tests). This record is the precondition of
that build and names it, as REQ-936 criterion 1(a) requires; the build slice merges only after
it is merged.

The four roles carry no administrator permission and no platform-scope permission; their rows in
the permission matrix are tenant scope.

The open questions of the plan stay open: which of the four roles signs a deviation with which
of the four meanings is the owner's (plan caveat C3, REQ-936 criterion 9), and the separation of
duties inside the QC beyond the one the code already enforces is not decided here.

## What does not change

- A module cannot create a role (0046 D10). Only an owner decision opens the set.
- The tenant-defined custom roles of the amendment of 15 Dec 2026 are unchanged: a bundle of
  grantable permissions, not a platform role.
- The two administrator catch-alls (TENANT_ADMIN and PLATFORM_ADMIN) keep every tenant-scope
  permission they hold today.
- STOREKEEPER (0081) and every other built-in role are unchanged.
- No permission, no route, no screen, no menu item, no realm file and no migration is changed by
  this record. The build of the four roles is REQ-936 (plan task M10).

## References

- 0046 D10, the closed role set and its amendment of 15 Dec 2026:
  `docs/migration/decisions/0046-admin-scopes-and-role-charter.md`
- 0081, the STOREKEEPER role, the precedent for a built-in role added by an owner decision:
  `docs/migration/decisions/0081-storekeeper-role.md`
- 0013, the role set and its CANDIDATE addendum:
  `docs/migration/decisions/0013-authorization-role-set.md`
- The MES phase 1 plan and its row M10: `docs/design/mes/13-phase1-plan.md`
- REQ-936, the build of the four roles and their grants: `docs/requirements.yaml`
- The role charter the matrix is written into: `docs/roles.md`
- Portfolio DECISIONS D-279 (access follows the normal role model, no special list) and D-290
  (this decision): `ai-dala-portfolio/DECISIONS.md`

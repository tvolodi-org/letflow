# Procurement: BA review of the runner scenarios (T-3912, 3 Dec 2026)

Read: the 8 BP and 4 SEC process files of `test/uat/processes/*PROCUREMENT*`, the chains `rc-bp-procurement` and `rc-sec-procurement`, and the 13 rows of `docs/bp/procurement.json`. Nothing was run on QA (D-194). Every file is `dry_run.blocked_by: module-not-installed-on-active-tenant` (checked in the files), so none of them has been played yet.

## Standing design rule (D-251/D-252)

The core of the module follows the books; tenant customization is preferred. Two sources for the module's core rules (separation of duties, versioned approval): ISO/IEC 27001:2022 Annex A 5.3 "Segregation of duties" (clause number from memory, UNVERIFIED), and COSO Internal Control - Integrated Framework (2013), principle 10 on segregation of incompatible duties (UNVERIFIED page). No deviation from the books was found in the scenarios. Not in scope here: whether the approval limits should be a tenant setting (today there are none; a tenant needing limits would use a customization point, not a core change).

## `says` rule

`scripts/uat/tests/test_runner.py` requires a step that uses the matcher `present` to say so. The procurement files use no `present` at all (grep count 0 in all 12 files; they use `exists`/`absent` only in BP-10), so the rule holds and no step needed a fix.

## Per process: what is covered and what is not

| BP row | scenario | covers | refusals present | not covered |
|---|---|---|---|---|
| 01 raise/submit/revise | BP-PROCUREMENT-01 | create, bad total 422, submit, replay, revise | storekeeper 403, other admin 404, **added:** empty lines 422, no credential 401 | 201 lines (limit 200) needs a generated body: runner gap G1; unknown department/unit 422 |
| 02 decide | BP-PROCUREMENT-02 | return, approve, stale hash, closed version, replay via 12 | storekeeper 403, anonymous 401; self-decision lives in 08 | reject decision (only return and approve are walked) |
| 03 officer/supplier/order | BP-PROCUREMENT-03 | officer, supplier replace, reference, line read | validation 422, unknown line 404, storekeeper 403, not approved 409 | closed request on supplier/reference; a 65-char source_system |
| 04 cancel/close | BP-PROCUREMENT-04 | cancel, replay, closed request | missing reason 422, closed 409, **added:** reason of 501 characters 422, storekeeper 403 | cancel of a line of a not approved request |
| 05 attachments | BP-PROCUREMENT-05 | add, list, replace, add after submit | bad type 422, other admin 404 | download of a file (binary answer: runner gap G2), storekeeper 403 on list (in SEC-02) |
| 06 permission matrix | SEC-PROCUREMENT-02 | 14 routes with storekeeper | 403 on all, 404, 422 | an admin of a tenant without the module |
| 07 cross-tenant | SEC-PROCUREMENT-03 | 8 routes, uniform 404, other tenant actor | 404 | none found |
| 08 separation of duties | BP-PROCUREMENT-08 | self-decision 403 before binding, others cannot change | 403 self_decision, 404 x3, storekeeper 403 | none found |
| 09 crafted bodies | SEC-PROCUREMENT-04 | client id/requester ignored, no token | 422, 404, 401 | none found |
| 10 uploads | BP-PROCUREMENT-10 | types, order of checks, one allowed file | 422 x4 | the 25 MiB limit (body of 25 MiB: G1); virus scan result |
| 11 token lookup | none | - | - | a scenario file: expired token and other realm need a per-step Authorization (runner gap G3); anonymous is checked in 02 s13 and SEC-04 |
| 12 idempotent retry | BP-PROCUREMENT-12 | same key same body, same key other body 409 | 409 idempotency_key_reused | two truly concurrent decisions (runner runs steps in sequence: G4) |
| 13 no start route | SEC-PROCUREMENT-01 | start by name 404 | 404, storekeeper | row is `partial`; unchanged |

Chains: `rc-bp-procurement` lists 01, 02, 03, 04, 05, 10, 08, 12 (all in the registry); `rc-sec-procurement` lists SEC-01..04. Every procurement file is in a chain.

## Gaps (runner tasks, not scenario defects)

Gaps: G1 a step body generated at run time (201 lines, a 25 MiB file); G2 a step that reads a binary answer (file download); G3 a per-step Authorization (expired token, other realm: BP-PROCUREMENT-11 has no scenario); G4 concurrent steps (two decisions at once). Also environmental: the module is not installed on an active QA tenant (the `blocked_by` of every file), a task of the operator.

## Changes made in the scenario files

- BP-PROCUREMENT-01: step s9 (no line: 422 validation; `lines([])` returns `required`, `lib/letflow/modules/procurement/purchase_request.ex`), step s10 (anonymous: 401).
- BP-PROCUREMENT-04: step s10 (reason of 501 characters: 422 validation; bound 500 at `line_events.ex`), step s11 (storekeeper: 403).
Not verified by a run: the 422 code name for the over-long reason is read from the shared "validation" shape used by s9 of the same file.

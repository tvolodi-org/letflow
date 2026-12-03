# MES backlog: runner acceptance outlines (T-4029)

DOCS ONLY (D-194): no QA call, no product change, no scenario-file edit. These are planned outlines, not runnable JSON and not evidence of acceptance. Nothing was run; the preflight was not run.
Input: `docs/bp/backlog-sharpened-mes.md` (T-3932, read against main `161d00f3f`). Its verdicts: READY = T-3793 (U2), T-3819 (L1), T-3820 (S1), T-3796 (M3), T-3797 (M6), T-3798 (M9). NEEDS A CHANGE OF THE ROW = T-3794 (U3), T-3795 (M2), T-3800 (M8): no outline here until the row is changed (their build task would be rewritten first).
Style read: `test/uat/processes/SEC-MES-03-module-management-per-role.json`, `BP-MASTER-14-no-credential-refused.json`; runner rules `scripts/uat/README.md` (`expect`, `expect_refused`, `present` vs `exists`, `requires`, `poll`, `save`).
Rule D-251/D-252: core as in the books, tenant customization preferred; sources are named by standard only, clause numbers are those of the input page and stay UNVERIFIED; no new clause number is given here.

## Common preparation (all outlines)

- Tenant: `qoimeks-qa2` (the only roster tenant with the stock module; `test/fixtures/uat/actors.yaml:159` area). That `mes_core` is installed there is UNVERIFIED; if not, every outline is BLOCKED-by-environment (see gap G1).
- Actors (roster names, logins from the acceptance credential source, never in a file): `admin` = `qoimeks-qa2-admin` (TENANT_ADMIN), `admin2` = `qoimeks-qa2-admin2` (second administrator, a different person, for the "releaser is not the producer" and four-eyes cases; its login is a precondition not verified here), `storekeeper` = `qoimeks-qa2-storekeeper` (STOREKEEPER). A QA-releaser actor does not exist: see G2.
- Every step that reads a nullable field uses `present` and its `says` text names it ("may be empty"); a value step uses `exists`. Every `present` step carries a `says`.
- Refusal cases per item: no permission (storekeeper), other tenant (record of tenant B reads not-found, identical to forbidden, INV-5), four-eyes or independence where the item has it. One unauthenticated step per group (no credential: refused, nothing changed).
- Counts are read at the start of the run (`save` a list size) and compared; no absolute number is written. Cleanup: every created record has a cleanup step with `requires`.
- A scenario that posts stock (S1 only) has an explicit My Tasks step: issuing starts a posting task for the tenant administrator role; `admin` claims and completes it, `admin2` the reversal where two people are needed.

---

## T-3793 MES-U2: conversion table and pure converter (catalog_items)

Process or function? A machine-only function with no human, no wait: not a business process. The scenario is a walk of the data (entering factor rows) plus calls of the converter. **The pure converter has no route until U3 (T-3794, verdict "change the row"):** outline steps 3-8 are therefore BLOCKED-by-gap G3 until U3 merges; steps 1-2 are executable through the entity routes.
Sources: ISO 80000-1 (quantities and units), UCUM (dimensioned units), IEC 62264-1 (unit of measure per material); all clauses UNVERIFIED.
Actors: `admin` writes the rows; `storekeeper` reads. Preconditions: an active item with a base unit and `density_kg_per_l` set, a second item without density, units kg, t, l, "big bag", "middle bag" active; read the count of conversion rows at the start.

| # | actor | step | says (checked) |
|---|---|---|---|
| 1 | admin | enter row tonne to kg, factor 1000, no item (generic) | row saved (`exists` id) |
| 2 | admin | enter item row "big bag" to "middle bag", factor 2, for the item | row saved; list size +2 from the start value |
| 3 | storekeeper | convert 3 tonne to kg | value literal "3000", `via` names the generic row |
| 4 | storekeeper | convert 1 big bag to middle bag, then the inverse | "2", then "0.5"; an item row beats a generic row of the same pair (add a generic row first, expect the item value) |
| 5 | storekeeper | convert 10 kg to l for the item with density, then back | the two values are each other's inverse, rounded to 9 decimals; the rounding flag is `present` (may be false) |
| 6 | storekeeper | refusals, one step each: no row; no density; kg to t by density; two rows that form a loop; factor 0 or negative on entry | five distinct refusal codes (names are from the build, not invented here); nothing written (list size unchanged, read after each) |
| 7 | storekeeper | enter a row | refused (no write permission); size unchanged |
| 8 | other tenant actor | read the first row by id | not-found, same answer as forbidden |

Empty case: no row for the pair, answer refusal "no row", never 1:1. Maximum case: factor with the widest decimals the type allows (read the type at run time) round-trips to 9 decimals; a factor beyond is refused on entry (limit from the entity definition, read, not guessed).
Acceptance (e) "no posting path calls the converter" is a source scan: G4, not a runner step.
Cleanup: delete the rows made (`requires` their ids).

## T-3819 MES-L1: lot quality status

Process or function? One lot, one writer, no wait: a document-form change, plus a permission. The hold decision as a human task belongs to M6.
Sources: 21 CFR Part 211 release and rejection of components; EU GMP Part I ch. 5/6 quarantine; ISO 9001:2015 8.6/8.7 (clauses UNVERIFIED).
Actors: `admin` (holds the new permission if the BA grants it: decision of the owner, see G2), `storekeeper` (does not). Preconditions: one old lot (created before the upgrade) and one new lot; the stock module flag `lot_hold_enabled` is NOT part of L1 (S2).

| # | actor | step | says |
|---|---|---|---|
| 1 | storekeeper | read the old lot | status `present` (reads "released" after backfill; old lots must not be empty) |
| 2 | admin | create a new lot through the normal lot route | status `present`, empty (new lots start with no status) |
| 3 | admin | set status of the new lot to quarantine with a reason | accepted; one audit entry more than at the start (read audit count first) |
| 4 | admin | set quarantine to released; then released to quarantine with reason | both accepted, two more audit entries |
| 5 | admin | set quarantine to rejected with reason, then try rejected to released | first accepted, second refused (rejected is terminal); status unchanged (re-read) |
| 6 | admin | quarantine or reject without a reason; an unknown status; none to released | each refused with its own code; status and audit count unchanged |
| 7 | admin | lot import or create route with a `quality_status` key | refused (no route or import can set it); status unchanged |
| 8 | storekeeper | set status | refused (no permission); status and audit unchanged |
| 9 | tenant B admin | set status of a lot id of tenant A | not-found, identical to forbidden |
| 10 | none | set status with no credential | refused, nothing changed |

Empty case: lot with no status (step 2). Maximum case: reason at the length limit accepted, one above refused (limit read from the entity definition).
Upgrade check (backfill is idempotent, touches only empty lots): G5.
Cleanup: lots made cannot be deleted if used; leave them rejected with a run-id note, say so in the result.

## T-3820 MES-S1: stock causes consume and produce

Process or function? Postings are the existing stock approval process with a task for a person; the two causes only add a handler each. Sources: ISA-95 / IEC 62264-2 material consumed/produced actuals; ISA-88 batch records; 21 CFR 211.188 (UNVERIFIED).
Actors: `admin`, `admin2` (claims the reversal), `storekeeper`. Preconditions (data): item, place, lot with a balance (read at the start: Balances rows, the balance of the item at the place), all stock definitions ACTIVE, four-eyes OFF for opening approval and ON for quick count, as in the roster note.

| # | actor | step | says |
|---|---|---|---|
| 1 | storekeeper | read balance B0 of the item at the place | value saved |
| 2 | storekeeper | issue a document with cause consume, quantity q (less than B0), batch reference in the related document | document accepted and the posting task started; balance still B0 until the task is done |
| 3 | admin | My Tasks: claim and complete the posting task | document posted; balance is B0 minus q |
| 4 | storekeeper | issue produce of quantity q2 to the place; admin completes the task | balance is B0 minus q plus q2 |
| 5 | admin / admin2 | reverse the consume (admin2 claims the reversal task where the rule needs a second person) | balance back to B0 plus q2 minus q plus q; reversal visible as a new entry, the original unchanged |
| 6 | storekeeper | consume more than the balance | refused `insufficient_balance`; nothing written (balance re-read equals the previous) |
| 7 | storekeeper | a consume with the cause but a place of another tenant | not-found, same as forbidden |
| 8 | storekeeper | complete the posting task | refused (the task is for the administrator role) |
| 9 | none | issue with no credential | refused, nothing changed |

Empty case: consume with quantity 0 refused. Maximum case: consume exactly B0 accepted, balance 0; B0 plus the smallest unit refused.
The "canary" that every old cause answers as before (21 commands, literals taken from main) and that old entries verify with their stored registration hash are not runner steps: G4/G6.
Cleanup: reverse the produce and the consume so the balance equals B0 (compare B0); both reversals need their tasks completed.

## T-3796 MES-M3: work order and batch record

Process or function? Human decisions, a status flow, waiting: a business process (planned, released, in progress, completed, closed, cancelled). Sources: ISA-88 batch record; IEC 62264-2 production request/response; 21 CFR 211.188 (UNVERIFIED). Depends on M2 (recipe, not READY): preconditions below require an approved recipe version made by the M2 build or seeded; until then BLOCKED-by-environment (G7).
Actors: `admin` (plans and releases), `storekeeper` (produces), `admin2`. Data: an approved recipe version for an active product item; a second product item with no approved version; read the count of work orders and batches at the start.

| # | actor | step | says |
|---|---|---|---|
| 1 | admin | create a work order for the product with the approved recipe | created; number follows the tenant document type (prefix not `WO`, that is maintenance) |
| 2 | admin | create a work order for the product without an approved recipe | refused with the recipe reason; count unchanged |
| 3 | admin | release the work order | status released; a batch exists, its number `exists`, unique; the batch names the recipe version |
| 4 | admin | approve a newer recipe version of the same product afterwards | the released batch still shows the first version (compare ids) |
| 5 | storekeeper | move batch to in progress, then completed, then (admin) closed | each accepted along the table; no stock posting made (stock balance unchanged: M4 posts) |
| 6 | admin | move completed to planned; cancel a closed batch | refused; status unchanged (re-read) |
| 7 | admin | create a second batch with an existing number | refused as duplicate; the number is never reused after cancellation (cancel a batch, create another, numbers differ) |
| 8 | storekeeper | release a work order | refused (no permission) |
| 9 | tenant B admin | read a batch of tenant A | not-found, same as forbidden |
| 10 | none | read with no credential | refused |

Empty case: tenant with no work order lists none, `present` on the list. Maximum case: the longest number the scheme allows accepted (width from the document type, read at run time), one more refused.
Cleanup: cancel open work orders made (`requires`).

## T-3797 MES-M6: QC sample, results and decision

Process or function? A decision by a person (release, hold, reject): business process. Sources: 21 CFR 211.22, 211.165, 211.84; EU GMP ch. 6; ISO/IEC 17025:2017; ISO 2859-1 (all clauses UNVERIFIED). Depends on L1 and M3 (G7). Tenant setting "releaser must not be the batch's producer" (default on) is a UAT assumption, to be confirmed by the process owner, and the input page says the row lacks it: the outline holds the independence step as PLANNED until the setting exists.
Actors: `storekeeper` produces the batch; `admin` is the QA releaser (G2); `admin2` is a second person. Data: a batch in progress with a lot in quarantine, a spec with two parameters and limits.

| # | actor | step | says |
|---|---|---|---|
| 1 | storekeeper | create a QC sample for the batch, enter two results inside the limits | pass computed by the server; per-line pass `present` |
| 2 | admin | decide release | lot goes quarantine to released; one audit entry; decision and status written together (re-read the lot) |
| 3 | storekeeper | second sample, one result above the upper limit; admin decides release | refused naming the failing parameter (field name only, no value in the answer); lot still quarantine |
| 4 | admin | decide hold on a released lot, with reason | lot back to quarantine |
| 5 | admin | decide reject; then release | reject accepted, release refused (terminal) |
| 6 | admin | decide without a reason on hold or reject | refused |
| 7 | storekeeper | decide release | refused (no permission); lot unchanged |
| 8 | the same user as the batch's producer | decide release (setting on) | refused with the independence reason; lot unchanged (PLANNED) |
| 9 | tenant B admin | read the sample | not-found, same as forbidden |
| 10 | none | decide with no credential | refused |

Empty case: sample with no result lines cannot yield a release. Maximum case: parameter at exactly the limit passes, one step beyond fails.
Cleanup: leave the lot rejected with a run-id note; samples cannot be deleted once decided (say so in the result).

## T-3798 MES-M9: deviation and signature object

Process or function? Opening a deviation, signing, closing: a human process. **No legal e-signature is built (input page, plan section 13 item 3): the outline checks a GMP-like signature object only and must never be read as a 21 CFR Part 11 or EU GMP Annex 11 acceptance.** Sources: 21 CFR Part 11 (11.50, 11.70, 11.10(e)), Annex 11, ICH Q7, ISO 9001 8.7 (clauses UNVERIFIED).
Actors: `admin` opens and signs, `admin2` signs as second, `storekeeper` reports. Data: an existing batch (from M3, G7) and a second batch id that does not exist (made up at run time with the run id, never a fixed id).

| # | actor | step | says |
|---|---|---|---|
| 1 | storekeeper | open a deviation for the batch, class minor, description | created, status open; audit +1 |
| 2 | storekeeper | open a deviation for the made-up batch id | refused, no record; count unchanged |
| 3 | admin | sign the deviation with a meaning text | signature `exists` with signer, time, meaning text, record id and a content hash |
| 4 | admin | sign with an empty meaning text | refused; no signature added (count re-read) |
| 5 | admin | change or delete the signature | refused; the signature unchanged (re-read) |
| 6 | storekeeper | edit the signed deviation | refused; text unchanged |
| 7 | admin2 | sign the same deviation as a second person | second signature accepted; first untouched; audit one entry per sign |
| 8 | storekeeper | close the deviation | refused (no permission) |
| 9 | tenant B admin | read the deviation | not-found, same as forbidden |
| 10 | none | open with no credential | refused |

Empty case: a deviation with no signature lists signatures `present` and empty. Maximum case: class critical accepted; a class outside minor/major/critical refused; description at the length limit accepted, one above refused (limit read from the definition).
Cleanup: close the deviations made with a run-id note; signed records are not deletable.

---

## Runner gaps (what the runner cannot express today)

- **G1** No roster tenant or actor is known to carry `mes_core` (the module has no permission and no type on main, so there is nothing to sign in against). Needs: install `mes_core` on `qoimeks-qa2` or a named MES tenant, then a roster entry. Owner decision.
- **G2** No QA-releaser actor and no role for the new L1/M6/M9 permissions: the roster has admin, admin2, storekeeper only. Who holds the permissions is a tenant choice the BA cannot decide for production; a new actor needs the roster request first. The outlines use `admin` as the releaser (UAT assumption, to be confirmed by the process owner).
- **G3** U2 has no route until U3 (T-3794) lands; U3 itself needs a permission decision (input page, verdict "change the row").
- **G4** Source scans ("no posting path calls the converter", "no route calls the causes except two handlers", canary of 21 commands with literals from main) are ExUnit pins, not runner steps. They stay in the build's tests.
- **G5** The upgrade step (backfill of old lots as released, idempotent on a second run) needs a pre-upgrade tenant state; the runner has no "run the upgrade" or "restore old data" step. Proven by an upgrade test, not by this outline.
- **G6** Old ledger entries verifying against their stored registration hash: no runner step reads or compares a hash of a registration.
- **G7** M3, M6, M9 need an approved recipe version, a work order and a batch; M2 (recipe) is not READY, so these cannot be built from a fresh tenant by the runner. They are BLOCKED-by-environment until M2 merges or a data generator for it is added FIRST (name it: MES recipe seed, a build task, not written here).
- **G8** "Audit count +1" needs an audit read route as the actor; whether a tenant-admin route lists audit entries per record is UNVERIFIED here; if none, the check moves to the build's route test.
- **G9** A setting switch ("releaser must not be the batch's producer") has no runner step to change a tenant setting and restore it; step M6-8 stays PLANNED.
- **G10** The runner cannot upload or read the printed batch report; M8 is out of this page (verdict: change the row; the catalog has only ru and kk, not en).

## Check lines (R8, six points, for the group when written as files)

1. Scope: `qoimeks-qa2` exists in the roster; no scope is a group name.
2. Actors: admin, admin2, storekeeper exist in that realm; live logins not verified here (D-194).
3. Host and screens: API-first; no screen label asserted; none of the MES routes exist on main yet, so every route name is "from the build".
4. Data: see each outline; recipe/batch seed missing (G7).
5. Executable: U2 steps 1-2, L1, S1 after their builds; M3/M6/M9 blocked by G7.
6. Dry run: not run (D-194). EXPECTATION CORRECTIONS: 0 (no scenario file written).

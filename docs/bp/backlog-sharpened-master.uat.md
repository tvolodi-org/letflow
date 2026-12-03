# Master backlog: runner acceptance outlines (T-4023)

DOCS ONLY; no QA calls, product changes or scenario-file edits (D-194).
Read against origin/main `386a01c1003f7eb90ac8881c9e64d3a54bd92a64`.
These are planned outlines, not runnable JSON or evidence of acceptance.

## Selection and sources

The input `docs/bp/backlog-sharpened-master.md` has one READY item:
NOTE FOR T-3792, BP-MASTER-14. Its acceptance (a)-(e) and two validator
refusals define this outline. T-3767, T-3768 and T-3769 have verdict
NEEDS A CHANGE OF THE ROW; they are not additional READY builds.
Their delivered/QA claims are not independently certified by this page.

Two recognised sources opened for this review:

- [RFC 6750, section 3.1](https://www.rfc-editor.org/rfc/rfc6750.html#section-3.1):
  an invalid bearer calls for 401; insufficient authority calls for 403.
  Its general permission to refresh does not override a deliberate refusal test.
- [RFC 7519, sections 4.1.4 and 7.2](https://www.rfc-editor.org/rfc/rfc7519.html#section-4.1.4):
  expiration limits validity (allowing configured clock leeway); failed JWT
  validation rejects the input. No claim here depends on an ASVS clause;
  the input page's ASVS citation remains UNVERIFIED.

Product sources opened: REQ-021 and REQ-134 in `docs/requirements.yaml`
(authentication order and real-verifier coverage); security invariants INV-1,
INV-4 and INV-5 in `docs/agents/instructions/security-invariants.md`.
These do not grant a runner permission or define a new production access rule.
Examples read: `test/uat/processes/BP-MASTER-14-no-credential-refused.json`
and `test/uat/processes/BP-MASTER-15-import-limits.json`.

This flow is a test-tool function, with no human approval, waiting or routing;
it is not a new business process or a document posting. Core follows the
authentication standards. Tenant customization supplies its existing realm,
host and actor bindings; it cannot weaken validation. No tenant option is added.

<!--
Scope: qoimeks-qa2 exists in the roster; BP-MASTER-14 is the map id, not a tenant.
Actors: actor-qoimeks-qa2-admin and actor-qoimeks-qa2-storekeeper exist; live sign-in remains an acceptance precondition, unverified here.
Host and screens: API-only; existing master routes come from BP-MASTER-14; no screen labels asserted; host reachability UNVERIFIED under D-194.
Data: org, locations, codes and catalog definitions must be active as required by the existing walks; no stock, balances, documents or new records needed for authentication refusals.
Executable: anonymous controls exist today; invalid-bearer and host cases remain planned pending T-3792; offline observations require runner tests, not a browser assertion.
Dry run: not run; D-194 expressly forbids QA execution in this task, including preflight.
-->

## NOTE FOR T-3792 — BP-MASTER-14

Actors and preparation: bind admin to `qoimeks-qa2-admin` (TENANT_ADMIN)
and storekeeper to `qoimeks-qa2-storekeeper` (STOREKEEPER), from
`test/fixtures/uat/actors.yaml:149` and `:161`. A valid control sign-in
uses those accounts through the credential source, never a committed password.
Invalid-bearer steps use locally generated test values and never sign in as
either actor. Anonymous means no account and no Authorization header.
Do not create an unknown-host tenant or an extra actor to make a case runnable.

Use existing BP-MASTER-14 bodies and run-scoped identifiers for its four
refused operations. For the permission control use BP-MASTER-15 s1's empty
catalog import body. The business words below are `says`, not UI labels.
Technical operation bindings stay outside those words.

| Step | Who / action | Check after this step | says |
|---|---|---|---|
| Anonymous control | Anonymous repeats each of BP-MASTER-14 s1-s4 separately. | Each `expect_refused.status` is 401; never combine a successful call into a refusal step. | Without signing in, no master data can be created or looked up. |
| Invalid format | Locally generated non-JWT bearer; repeat each existing refused operation. | 401; refusal detail matches the product invalid-bearer answer; offline spy sees the generated value, no actor login and one application request. | An invalid sign-in credential gives no access. |
| Wrong signature | Locally generated JWT-shaped bearer signed with a disposable local key, never an issuer key; repeat the operations. | Same 401 and detail; no replacement by a valid actor credential or second request. | A credential signed by an untrusted party gives no access. |
| Expired | Locally generated test token with past expiration beyond the verifier's configured leeway; repeat the operations. | Same 401 and detail; generated expiration is checked locally; no refresh or second request. A 401 alone does not prove expiration was the failing verification stage. | An expired test credential gives no access. |
| Unknown host | Anonymous uses the planned host override with an unbound test host, absent from preflight's accepted hosts. | Offline transport observes that host unchanged; later application walk must receive an HTTP refusal and no tenant data. DNS failure, TLS failure or timeout is an environment fault, never a passing refusal. | An unrecognised destination must not reveal a company's data. |
| No permission | Storekeeper signs in normally and sends the empty catalog import of BP-MASTER-15 s1. | 403; the role has no `EntitiesRecordsImportAnyType`; no conversion or import occurs. | A storekeeper cannot import the item catalogue. |
| Other tenant | Repeat the invalid-bearer cases with the untrusted test token claiming the other realm already named in the roster (`qoimeks-qa`), on the target tenant binding. | Same 401 invalid-bearer detail; no records from either company. This is an invalid credential control, not proof about a valid foreign token. | An invalid credential claiming another company gives no access. |
| After refusals | End the walk without any accepted write. | No run-owned created identifiers or pending cleanup; offline spies establish that refused calls never turn into accepted retries. Data non-mutation through the real application still needs the scoped readback described below. | These attempts leave no master data to clean up. |

For invalid-bearer detail use the product's `invalid or expired bearer token`,
not a guessed JSON `invalid_token` field: `lib/letflow/plugs/auth_pipeline.ex:262`
and `test/letflow/plugs/auth_outage_test.exs:187` show the mapping and assertion.
Compare equivalent refusal answers after excluding `trace_id`; do not compare
an absent credential's detail to an invalid credential's detail.
The import authority control is grounded in
`lib/letflow/routers/entities/record_import.ex:81` (write check) and `:102`
(wide import scope), with the existing BP-MASTER-15 s1 as scenario precedent.

Four-eyes: not applicable to this READY item. No approval, document, payment
or ledger posting exists in the flow. No second administrator, My Tasks action
or four-eyes configuration change is justified; adding one would test another scope.

Empty case: no credential uses the anonymous control; an empty catalog list
must still be refused for the storekeeper, rather than succeeding because it
contains no rows. Do not invent an empty-string forged-option contract.
Maximum case: exercise every one of the three named bearer kinds against
every one of the four existing operations. The input specifies no token-length
or host-length maximum; no numerical boundary is invented. Oversized-input
limits need a sourced specification before a separate boundary walk is added.

## Offline acceptance and current runner gaps

| Input criterion | Required evidence, without QA | Current limitation / disposition |
|---|---|---|
| (a) All bearer kinds replace actor login | Fake transport captures each generated bearer in memory; credential helper is never called for the step. | `scripts/uat/runner.py:1260` chooses saved sessions or actor tokens; add the planned option in T-3792. Do not invent its JSON key here. |
| (b) 401 and secret handling | Fake 401 is judged as refused; generated token belongs to the secret set before dispatch; inspect run records, context and summary to prove the full token is absent. | Existing secret mechanism at `scripts/uat/runner.py:1958` handles environment bearers; generated invalid values need equivalent registration. A real application's 401 remains a later walk. |
| (c) Unknown host | A fake response proves the exact supplied test host reached transport without preflight substitution and the refusal is checked. | Host override contract is not yet specified. Its later real destination needs controlled routing to the application, not an arbitrary external server. Exact HTTP status/body remains UNVERIFIED, not inferred from an unknown realm. |
| (d) Retry disabled | Fake transport returns 401, then would return success; assert exactly one call and zero refresh/login calls. Also retain ordinary-session refresh regression coverage. | Saved-session refresh at `scripts/uat/runner.py:1275` and actor retry at `:1298` must be bypassed by the planned option. Response assertions alone cannot observe this. |
| (e) Validator and tests | Offline tests cover each bearer kind and the host option; accept a correctly refused tenant-route step; reject forged option without `expect_refused`, and reject its use on an admin route before transport. | Extend `scripts/uat/check_processes.py:480` step validation and document syntax; test accepted and rejected shapes without model or network. |

Additional gaps retained, not silently passed:

- Valid other-tenant credential: the existing scenario description lists it
  as a gap. Token realm selects tenant under REQ-021; a valid foreign token
  is not automatically a 403. A separate sourced tenant-isolation walk must
  assert own-tenant data only, using roster actors and distinct scoped fixtures.
  This page does not decide new host/token binding behaviour.
- Unknown host is not unknown issuer. Tenant-config lookup is also a different
  surface; it must not stand in for the protected-operation refusal.
- Scoped non-mutation: response-only checks cannot prove storage unchanged.
  Future executable extension needs authorised readback filtered by this run's
  attempted identifiers before and after each write refusal (query shapes
  confirmed from handlers/tests), or handler-not-called evidence in offline tests.
  Do not compare whole shared-tenant totals or claim the spy proves real storage.
- Expired synthetic tokens may also have an invalid signature; isolate expiry
  in verifier tests if an expiry-specific claim is required. Never obtain a real
  expired user token merely to satisfy this outline.
- `present` is not used as a substitute for any value assertion here. If a
  later step uses it, include `says` explaining why null/empty is acceptable,
  per `scripts/uat/README.md:110`; refusals require an exact status.

Keep unsupported steps planned until T-3792 merges. This document neither
lifts blockers nor certifies live logins, deployment settings or QA acceptance.
EXPECTATION CORRECTIONS: 3 — presence is not non-empty; product refusal detail
is not the RFC error-field name; unknown host is not unknown realm.

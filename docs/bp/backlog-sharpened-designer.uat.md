# UAT outline for the READY items of the area designer (T-4025)

Docs only (D-194): nothing was run, no scenario file is edited, no product code. Input: `docs/bp/backlog-sharpened-designer.md` (T-3929), read on origin/main. Rule D-251/D-252: the core follows the books, tenant customization is preferred; a source not opened here is marked UNVERIFIED; no clause numbers are invented. The outline below is written in the shape of the files under `test/uat/processes/` (read for the style: `BP-DESIGNER-09-saved-list-view.json`, `BP-DESIGNER-19-integration-mappings-read-refuse.json`; step format `scripts/uat/README.md`, "One step").

## Which items are READY

| Item | Verdict in the page | Scenario outline here |
|---|---|---|
| T-3787 BP-DESIGNER-19-W integration mappings screen | READY | **yes, section A** |
| T-3786 BP-DESIGNER-20-W scheduled jobs screen | NEEDS A CHANGE OF THE ROW | no (section B) |
| T-3763 SC-A (scenarios 07, 08, 09) | delivered (#5379) | no |
| T-3764 SC-B (scenarios 10, 11, 15) | delivered (#5375) | no |
| T-3815 SC-C (04, 05, 29/30/32) | delivered except 32 | no (section B) |
| T-3828 BP-DESIGNER-36-R split of `DefinitionEditorPage.tsx` | NEEDS A CHANGE OF THE ROW | no (section B) |

Only the READY item gets an acceptance scenario. The others are listed with the reason, so that nobody writes a scenario against a row that is wrong.

---

## A. T-3787 — integration mappings screen (READY)

### A.1 What the scenario proves (behaviour, not wording)
Basis: the page's acceptance (a)-(e); the routes of `lib/letflow/routers/integration_mappings.ex` (POST `/`, GET `/`, GET `/:id`, PUT `/:id`, DELETE `/:id`); permission `IntegrationMappingsManage` (TENANT_ADMIN and PLATFORM_ADMIN only, router moduledoc); map entry BP-DESIGNER-19. Practice: message-translator / canonical-data-model mappings (Hohpe and Woolf, EIP, UNVERIFIED pages); least privilege for the refusal case (ISO/IEC 27001:2022 Annex A access control, as the sibling file BP-DESIGNER-19-integration-mappings-read-refuse already cites; clause numbers not re-opened here). Customization point: the mapping content is tenant data (name, direction, up to 100 rules: `@max_rules 100` in `lib/letflow/integration_mappings.ex`).

**Two corrections the writer must make to the row before the scenario is written (found by reading the router):**
1. The page's criterion (d) says a 422 "shows the server's field reason". The router answers every validation failure with ONE fixed body, `"invalid integration mapping"`, and echoes no value (`routers/integration_mappings.ex`, `error(conn, {:invalid, _code})`; moduledoc "Every validation failure is the same 422 body"). So the scenario can only expect the status 422 and the fixed text, and the screen cannot show which rule is wrong unless a core change adds a code. Decision for the owner: accept a generic message on the screen, or open a core change. The scenario below expects the fixed reason, not a field reason.
2. The 409 body is the fixed text `"integration mapping is in use"` (same file, `error(conn, :in_use)`), not a reason naming the webhook subscription. Expect that text only.

### A.2 Actors (roster, tenant `qoimeks-qa2`, as in the sibling file)
- `admin` = `qoimeks-qa2-admin` (TENANT_ADMIN): holds the permission.
- `storekeeper` = `qoimeks-qa2-storekeeper` (STOREKEEPER): holds no grant for it (permission matrix `priv/permission_matrix/effective.golden`; the sibling file relies on the same fact).
- No second tenant actor is invented. Other-tenant case: see A.5.

### A.3 Steps (API level, runner format; id, actor, call, expectation, `says`)
Preconditions: none beyond the tenant; names carry `${run_id}`. Record the count of the list at the start (s1) and compare to it later; no absolute count is written.

| id | actor | call | expect | says |
|---|---|---|---|---|
| s1 | admin | GET `/api/v1/integration-mappings` | 200, `$.items` `{"present": true}`; save `count_before` | "The list may be empty on a tenant with no mappings, so only the key is judged (present)." |
| s2 | admin | POST same path, body `{"name":"uat-map-${run_id}","direction":"outbound","rules":[{"from":"a","to":"b"}]}` | 201, `$.name` equals the sent name, `$.direction` `outbound`; save `map_id` | Rule body shape: confirm `from`/`to` keys against `validate_definition/1` before writing (UNVERIFIED here: the page says "rules `from`/`to`"; the rule keys list is in `integration_mappings.ex` lines 110-180, not fully read). |
| s3 | admin | GET `/:id` | 200, name equals; `$.rules` `{"exists": true}` | "The mapping read back is the one saved." |
| s4 | admin | GET list | 200, the item with `${map_id}` is present (`$.items[?id=${map_id}]` exists), count is `count_before` plus 1 | "Count compared to s1, not to a fixed number." |
| s5 | admin | PUT `/:id` with the FULL document: same name, direction, rules of s3 plus one added rule | 200; `$.rules` holds both rules | Acceptance (b): the PUT replaces the whole rule list, so the step sends back every loaded rule. |
| s6 | admin | PUT `/:id` with the rules of s3 only (one rule) | 200; a GET shows one rule | "A PUT that omits a rule removes it: the screen must therefore send all loaded rules." (proves why (b) matters). |
| s7 | admin | PUT `/:id` with `direction` `"sideways"` | `expect_refused` 422, text "invalid integration mapping" | "Refused; nothing stored." |
| s8 | admin | GET `/:id` | 200, direction still `outbound` | Check the "nothing stored" claim through a read, as the skill demands. |
| s9 | admin | DELETE `/:id` | 204 | "Deleted." |
| s10 | admin | GET `/:id` | `expect_refused` 404 | "An absent id answers one fixed 404 for a holder." |

### A.4 Refusal, empty and maximum cases
- **No permission:** storekeeper GET list and POST (body `{}`) are already played by `BP-DESIGNER-19-integration-mappings-read-refuse` (403, identical, guard answers before the body is read). The new file does not repeat them; add ONE step: storekeeper PUT and DELETE on `${map_id}` (created at s2, before s9) → 403, then the same two calls on a random UUID (`${uuid1}`) → the same 403 (INV-5: existing and absent id are indistinguishable). Put these two steps between s6 and s9.
- **Four-eyes:** not applicable; the routes have no approval rule (router moduledoc names none).
- **Empty case:** s1 on a tenant with no mappings gives `items` present and empty; judged by `present`, not by a count. The screen's empty state is a screen check (A.6).
- **Maximum case:** POST with 101 rules → refused 422 (`@max_rules 100`); a POST with exactly 100 rules → 201 (boundary accepted, its own step, then deleted). The 101-rule body is large: the runner can take it from a saved variable only if it can build a list of N items (see runner gap R2).
- **Delete while linked (409):** needs a webhook subscription that names the mapping (`lib/letflow/routers/webhooks.ex`: the subscription carries the mapping id). Steps: create the webhook subscription pointing at `map_id` (body to be read from `routers/webhooks.ex`, not guessed; outbound URL rules INV-9 apply, so the URL needs a value the platform accepts), DELETE the mapping → 409 text "integration mapping is in use", GET shows the row kept; cleanup deletes the subscription first, then the mapping. If the webhook create needs a URL the QA tenant refuses, mark the step BLOCKED-by-environment and say so in the header.
- **Other tenant:** routes take the tenant from the credential only (moduledoc, INV-1/INV-10); an id made in another tenant answers the same 404 as an absent id. `SEC-DESIGNER-05` already walks the unknown-id 404 (named in the sibling file); do not repeat. A cross-tenant read with a real foreign id needs a second tenant actor holding the permission: not in the roster of `qoimeks-qa2`; state it as a precondition, do not invent an actor.

### A.5 Cleanup (restores the start state)
`c1` admin DELETE `${map_id}` (expect 204 or 404; `requires` the s2 save), `c2` the webhook subscription if created (before c1). Compare the final list count with `count_before`. The 100-rule mapping has its own delete.

### A.6 Screen checks (the web page, `web/src/pages/mappings/`, planned, not on main)
The runner plays HTTP only (see R1). The screen acceptance (a)-(e) is therefore checked by the component tests and the shots matrix of the build task, not by the runner. A UAT run with a browser would check, in business language: the list is ordered by name (the route sorts by name; verify with two mappings whose names differ at the first letter); edit and save keeps every rule; a 422 keeps the form and shows the one fixed message; a 409 keeps the row and shows the in-use message; the storekeeper's menu has no such entry (nav role pin `navRoleWalk`, +1 for admin); every text exists in en, ru and kk. Any text assertion uses a label that exists in the catalog after the build (look it up then; none is named here because none exists yet).

### A.7 Runner gaps
- R1. No browser/screen step in the runner (README sections 1 and 2 describe API, `wait_task`, `upload`, `http_as` only): screen acceptance has no runner form today. A browser script written by the UAT runner (per the BA rules) is the way; the outline above is its API half.
- R2. No step kind to build a body with N generated items (the 100/101-rule boundary): a fixed body of 101 rules written out in the file works but is long; a `repeat`-style body generator would help (UNVERIFIED that none exists: README not searched for "generate").
- R3. A webhook subscription step needs a target URL the tenant accepts; nothing in the roster says one exists on QA.

---

## B. Items that get NO scenario yet (reason; no file is written for them)

- **T-3786 scheduled jobs screen (BP-DESIGNER-20-W).** Verdict "NEEDS A CHANGE OF THE ROW": with the flag off the routes answer 404 for everyone (`lib/letflow/routers/scheduled_jobs.ex`), so "shows off while the flag is off" cannot be tested; and a monthly rule is not expressible (minutes from a UTC anchor, `lib/letflow/scheduled_jobs/schedule.ex`). A scenario written now would assert a behaviour that cannot happen. Once the row is fixed, the API half is: admin lists (200, `next_run_at` present), create with an OIDC credential only (403 `api_token_not_allowed` for a token, 422 `invalid_scope_node`), enable, disable; the flag-off 404 is a precondition of the environment, not a step. Not written: the flag state of QA was not read here.
- **T-3763 (07, 08, 09) and T-3764 (10, 11, 15).** Already on main as process files (#5379, #5375). Acceptance left: a dry run of the existing files. No new scenario.
- **T-3815 (04, 05, 29/30/32).** 04, 05, 29, 30 are delivered. The open piece, BP-DESIGNER-32 (sandbox and kill switch), changes a platform-wide switch: it needs a disposable tenant (`dry_run.tenant` grepped in `test/fixtures/uat/scenarios` first), the switch put back in cleanup, and the refusal rule naming the actor's grant. Not outlined: no disposable tenant exists in the roster; that is a precondition to open, not an actor to invent.
- **T-3828 split of `DefinitionEditorPage.tsx`.** A refactoring with no behaviour change. Its acceptance is the 8 unedited test files plus equal shots; no runner scenario applies (R1).

## C. Checks done and not done
- Done: read the page on origin/main (94 lines), the integration-mappings router (all five routes and the `error/2` clauses), the head of `lib/letflow/integration_mappings.ex`, the sibling process file BP-DESIGNER-19, and the README's step format.
- Not done (UNVERIFIED, to confirm by the build task): the exact rule keys accepted by `validate_definition/1`; the webhook create body; whether an N-item body generator exists; the flag state on QA. Nothing was run on QA.
- EXPECTATION CORRECTIONS: 2 (422 body is one fixed text, not a field reason; 409 body is the fixed in-use text).

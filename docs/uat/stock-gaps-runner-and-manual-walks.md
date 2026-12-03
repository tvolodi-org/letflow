# Stock area: processes with no runner scenario (T-3700, design only)

Source: `docs/bp/stock.md` section "Gaps of the area" (22 processes without a runner scenario at the time of
writing) and `docs/bp/stock.json`. Nothing here was run on QA (D-194: the runner plays the scenarios later).
Status words: READY = the route/screen is on main and the scenario file is merged with this change;
WAITING FOR <task> = needs something not yet merged; MANUAL = a person with a device must do it.

## Written in this change (5 runner scenarios, `test/uat/processes/`, chain `test/uat/chains/rc-stock-documents.json`)

| Process | Scenario | Status | What it walks | Refusals in it |
|---|---|---|---|---|
| BP-STOCK-03 write off | BP-12-write-off | READY (not yet played) | receipt, write-off with reason, Post task by the administrator, balance falls, cleanup by reversal | reason not on the list, reason "other" with no text: 422 `reason_invalid` |
| BP-STOCK-05 hand over | BP-13-hand-over | READY (not yet played) | hand-over between two places of one org unit | same holder: 422 `sides_equal` |
| BP-STOCK-06 return | BP-14-return | READY (not yet played) | return between two places, filed by the org unit | same sides: 422 `sides_equal` |
| BP-STOCK-14 draft find/correct/discard | BP-15-draft-find-correct-discard | READY (not yet played) | create, read, replace, discard (204, then 404); issued document fixed | 409 `document_not_draft` on discard and replace |
| BP-STOCK-15 reads | BP-16-balances-movements-and-reads | READY (not yet played) | balances, movements, documents list, posting rule, reconcile (administrator) | tenant key in query 422 `invalid_filter`; future day 422 `as_of_date_in_future`; storekeeper 403 on reconcile |

Cross-tenant and permission refusals of these routes are walked once for the whole area in SEC-STOCK-04 and
SEC-STOCK-05 (not repeated per file). Sources read: `lib/letflow/modules/stock/documents/shape.ex` (reasons,
`sides_differ`), `kinds.ex` (side keys per kind), `router.ex` (`PUT/DELETE /documents/:id`, `params/2`, balances
keys), and the neighbouring scenarios BP-02, BP-03, BP-05, SEC-STOCK-05.

UAT assumption, to be confirmed by the process owner: BP-13 hands over by place only, because the roster
(`actors.yaml` for the smoke tenants) gives one responsible person; the "to another person" half is manual
(below). Not played here: print forms (Z-1, Z-2, Z-3, Z-5, Z-6, Z-7) answer a file, which the runner cannot
compare; manual walk 1.

## Manual walks (a person, a device or a file)

1. **Print forms (BP-STOCK-11, part of 15).** Storekeeper opens a posted document and the stock card / stock
   sheet, prints PDF and DOCX; checks kind-to-form (receipt Z-1, issue Z-2, transfer/hand-over/return Z-5,
   write-off Z-6) and that an issued-only document of the wrong kind is refused. Expected: file opens, numbers
   equal the screen. Refusal: another tenant's document id answers 404.
2. **Hand over to a second responsible person (BP-STOCK-05).** Needs a second active responsible employee: ask
   the tenant administrator to name one (do not invent). Repeat BP-13 with a different `to` responsible.
3. **Microphone and voice (BP-STOCK-47, 50, 51, 52, 25).** Mobile voice panel on a real phone (iOS and Android):
   dictate a document, open the voice help page, change pause/mode settings, deny the microphone and read the
   fix text of the platform. Hardware and a real person are required; the runner cannot speak. Expected: draft
   fields filled, one visible line per send. Refusal: microphone denied shows the platform's fix text.
4. **Old-app address and token/host (BP-STOCK-22, 23, 24).** Covered for refusals by SEC-OLD-01..09; upload type
   and size limits (23) need a file of each wrong type: manual until a runner upload step exists.

## Left for a second task (not written here, with the reason)

- BP-STOCK-07 opening balances, 18 change of kind, 17 typed/voice draft API, 53 units shown by code and name
  (a screen sweep: needs a browser script): READY on main, to be written next.
- BP-STOCK-46, 48, 49, 54 are `partial` or `planned` in the map: WAITING FOR their build tasks; do not write
  scenarios that describe planned behaviour as current.

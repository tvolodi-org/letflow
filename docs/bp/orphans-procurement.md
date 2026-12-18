# Orphans of the procurement area

Every inventory item of the area (the 16 routes of `lib/letflow/modules/procurement/router.ex`) is used by at least
one process of `docs/bp/procurement.json`, so there are no orphans.

The inventory lists routes only: the module has no pack, no screens, no write handlers and no `*rules*`/`*policy*`
files (`python3 scripts/uat/bp_inventory.py procurement --summary` gives `{"route": 16}`). There is no procurement screen
in `web/src`; every process is an API process.

| function | file:line | what it does | history | why it exists | proposed action |
|---|---|---|---|---|---|

## Orphan review (BA, D-169, T-2560, 2026-11-21): decision for every entry

Entries come from the earlier notes of this file and from the `docs/bp/dead-code.json` rows of area `procurement`;
each re-checked with `grep -rn` over `lib/` and `test/` and `git log -S`. They are function-level, so not table rows (the
table accepts inventory items only). Nothing is deleted.

**(a) Used, and in the map (leaves the list).**
- `LineEvents.record_officer/3`, `record_supplier/3`, `record_reference/3`, `cancel_line/3`
  (`lib/letflow/modules/procurement/line_events.ex`; dead-code.json says `dynamic_suspect`): they are called by
  the router (`router.ex..21`, the officer, supplier, reference and cancel routes), so they are system functions of
  BP-PROCUREMENT-03 and BP-PROCUREMENT-04. Added 2026-10-29, `b999e3e81` (GH #3188, REQ-558).
- `PurchaseRequests.update_draft/4` (`lib/letflow/modules/procurement/purchase_requests.ex`). What: the requester replaces the content of an open draft.
  Callers: the router (`router.ex`, the `POST /purchase-requests/:id/edit` route) and the tests; it was an orphan
  until T-3829 gave it that route, so it is a system function of BP-PROCUREMENT-19. History: added 2026-10-28,
  `706c31874` (GH #3162, REQ-544 part 1). Why: part-1 context API before the BPM submit operation of part 2 replaced
  the flow. Proposal: none; the draft edit is part of the request lifecycle of BP-PROCUREMENT-19.

**(c) Real orphans (no production caller; kept, with proposal).**
- `PurchaseRequests.submit/3` (`lib/letflow/modules/procurement/purchase_requests.ex`). What: issues the requester's own draft. Callers:
  `test/letflow/modules/procurement/purchase_requests_test.exs` only; production uses `submit_for_bpm/3`
  (BP-PROCUREMENT-01). Same history. Proposal: the owner may remove it as superseded by `submit_for_bpm/3`; it is not removed here.
- `PurchaseRequest.priorities/0` and `kinds/0` (`lib/letflow/modules/procurement/purchase_request.ex`; dead-code.json `no_caller`). What: return the
  accepted priority and line kind lists. No caller in `lib/` or `test/`. History: added 2026-10-28, `706c31874`. Why: a
  list for a form that does not exist. Proposal: KEEP until a procurement screen needs the lists (REQ-544 has no screen yet).

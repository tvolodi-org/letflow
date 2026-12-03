# Procurement: manual walk for what the runner cannot play (T-3728)

Design only; nothing was run on QA (D-194). Status of every item: WAITING FOR the install of the procurement
module on an active QA tenant (no tenant of the roster has it, see `dry_run.blocked_by` of the SEC-PROCUREMENT files).
There is no procurement screen in `web/src` (no `web/src/modules/procurement`, no route in `web/src/router.tsx`), so
every walk is done with an HTTP client as a tenant administrator.

## Scenarios written (runner, status WAITING FOR the module install)

BP-PROCUREMENT-01, 02, 03, 04, 05, 08, 12 in `test/uat/processes/BP-PROCUREMENT-*.json`, registered in the chain
`test/uat/chains/rc-bp-procurement.json`. They need the second administrator `qoimeks-qa2-admin2` (on the roster,
account is a UAT assumption, to be confirmed by the process owner) and two inputs (an active department, an active unit).

## BP-PROCUREMENT-10: upload types, size and scan (manual)

Why not the runner: a 25 MiB body is refused 413 by the 2 MiB JSON limit first, an infected file needs the scanner
outage or a test signature, and the download headers are on a binary body.

1. Create a draft request (as BP-PROCUREMENT-01 step 1). Expected: 201.
2. Attach a file whose type is `text/html`. Expected: 422 `content_type_not_allowed`; the file list stays empty.
3. Attach a body over 2 MiB. Expected: 413 (the pipeline limit answers before `file_too_large`).
4. Attach a file with the standard anti-virus test string (EICAR) as `application/pdf`. Expected: 422 `infected`, nothing
   stored. With the scanner stopped: 503, nothing stored (only where infra can stop it).
5. Attach a small PDF, then download it (`GET .../attachments/:attachment_id/content`). Expected response headers:
   `content-disposition` attachment, `cache-control` no-store, `x-content-type-options` nosniff; the type is the stored
   allow-listed one.

## BP-PROCUREMENT-11: token and tenant lookup (manual)

Why not the runner: the runner mints tokens only for roster users; a wrong, expired or other-realm token needs a hand-made one.

1. Call `GET .../purchase-requests/<any id>` with no header, then with `Authorization: Basic x`. Expected: 401, text
   "missing or malformed Authorization header".
2. With a garbled bearer token, and with an expired token. Expected: 401 "invalid or expired bearer token".
3. With a valid token of another realm on this tenant's host. Expected: 401 "token realm does not match tenant".
4. On a purged tenant. Expected: 403 `tenant_inactive`. (Needs a throwaway tenant: do not purge a roster tenant.)
5. After each call read the request list: nothing changed. The no-token part is already covered by SEC-PROCUREMENT-04.

## BP-PROCUREMENT-12, the busy answer (manual)

Hold the row lock of one request from a second session for over 2 s and send a decision: expected 503 `busy`, nothing
written. Needs database access on the tenant; infra does it, not the runner.

## Left out of this change

BP-PROCUREMENT-13 (partial, has SEC-PROCUREMENT-01; its own gap is not a missing scenario). No process of the area is
left without a scenario or a manual walk.

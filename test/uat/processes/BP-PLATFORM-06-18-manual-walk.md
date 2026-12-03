# Manual walk: the provisioner interface and its credential class (BP-PLATFORM-06, BP-PLATFORM-18)

Status: DESIGN ONLY, nothing was run on QA (D-194). WAITING FOR the QA deployment to carry a provisioner credential (infra; `LETFLOW_PROVISIONER_CREDENTIAL_SHA256`). The files `BP-PLATFORM-06-provisioner.json` and `SEC-PLATFORM-08-provisioner-credential-class.json` stay blocked (`qa-provisioner-config`) until it is configured.

What changed on the runner side: the blocked reason of both files (the runner cannot send the credential or call `/admin/v1`) is out of date. `scripts/uat/README.md` (line 157) documents a step with `platform_route: true` and `bearer_env: <NAME of an environment variable>`; `check_processes.py` accepts `/admin/v1/` paths on such a step; `BP-QA-PKCE-TEST.json` step r1 is a working example of the create call (`timeout_s` 75). So once QA is configured, the two scenarios CAN be written as runner steps; this walk is the design of those steps and a manual fallback.

Source of the behaviour: `lib/letflow/routers/admin_v1.ex` (moduledoc table and `class_gate`: a read credential may call only GET /tenants/:id, everything else is 403 before any body is read; an unconfigured deployment answers the standard unmatched-path 404), `test/letflow/routers/admin_v1_test.exs`.

## Preconditions

- The write credential and a separate read credential of QA, held by the walker as environment values (never written in a file or a log).
- A throwaway tenant id (a fresh UUID) and a hostname under the QA suffix; demo tier. The demo cap and the daily budgets are not exceeded (a 409 with `limit` means stop).

## Steps and expected results (write credential)

1. Create the tenant (POST /admin/v1/tenants, body as in BP-QA-PKCE-TEST step r1). Expect 201, or 202 when the process has not finished in the wait, with the tenant id and a status.
2. Repeat the identical create. Expect 200 (replay), same tenant id, no second tenant.
3. Read the tenant (GET /admin/v1/tenants/<id>). Expect 200 with id, status, tier, created and expiry dates.
4. Suspend, resume, expire (POST .../suspend, .../resume, .../expire). Expect 200 each with the new status. Check on the platform registry screen that the status followed.
5. Delete (DELETE /admin/v1/tenants/<id>). Expect 202 while retention runs (deactivated) or 200 deleted; 409 for a production tenant. On QA the purge needs retention zero (LETFLOW_PROVISIONER_RETENTION_DAYS); if it answers 202, the cleanup is finished by the platform purge after the retention.

## Refusal steps (BP-PLATFORM-18)

R1. No credential, on every route above: 401 `unauthorized`.
R2. A wrong credential: 401, identical body to R1.
R3. The read credential on each write route (create, suspend, resume, expire, delete): 403 `unauthorized`, with no tenant created or changed (check by step 3 with the read credential: 200, status unchanged).
R4. The read credential on GET /admin/v1/tenants/<id>: 200 (the one route it may call).
R5. Any other path under /admin/v1 (for example /admin/v1/users): 404 `not_found`; there is no list, user or token route.
R6. On a deployment with no credential configured: the standard unmatched-path 404, byte for byte the same as for a random path (the way to tell "not configured" apart is only this identity).
R7. Create many times quickly: 429 with `retry-after` (the edge also limits 5/s, burst 10; do not mistake the edge answer for the product's: a 401/403/429 from the edge is not a product answer).

## Runner design when unblocked

One file per entry: BP-PLATFORM-06 steps 1-5 with the write credential variable and cleanup of step 5; SEC-PLATFORM-08 steps R1-R7 with `expect_refused` naming the credential class, not a user role (the actor is a credential, not a roster user). Both need the QA variable names agreed with infra. Remaining: this is a task for the writer once QA is confirmed configured; do not write the runnable files before (a GET probe of the credential does not prove that create is accepted).

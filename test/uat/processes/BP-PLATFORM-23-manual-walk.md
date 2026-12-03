# Manual walk: check a certificate by its public handle (BP-PLATFORM-23)

Status: DESIGN ONLY, nothing was run on QA (D-194). The runner cannot play this process yet, so the walk is manual.

Why not the runner: the static check (`scripts/uat/check_processes.py`, `check_path`) accepts only `/api/` routes it can match in the router files, and the `/api/public/<kind>/:handle` mount of `lib/letflow/routers/public_read.ex` is not matched. The unknown-handle half is already written as the draft `test/uat/processes/planned/BP-PLATFORM-23-certificate-public-handle.draft.txt` (READY as text, WAITING FOR a runner task that teaches the check that mount; then rename it to `.json` and dry-run it). The success half cannot be a runner step in any case: the handle is shown once, by the exam application, and no runner step reads it back.

Source of the behaviour: `lib/letflow/routers/public_read.ex` (show handler and catch-all: every non-success is the same 404, a 429 comes first from `PublicReadRateLimit`), the page `web/src/pages/VerifyCertificatePage.tsx`, the route test `test/letflow/routers/public_read_test.exs`.

## Preconditions

- A certificate was issued in the exam application (process BP-EXAM-06, "results and certificate") and its public handle was given out. READY if BP-EXAM-06 is merged; the walker notes the handle at the moment it is shown, because it is shown only once.
- No sign-in is needed. Use a private browser window with no session.

## Steps and expected results

1. Open the verify page of the company with the noted handle. Expect: the page shows the certificate data (holder, exam, date, valid), no sign-in prompt.
2. Open the same page with one character of the handle changed. Expect: a not-found notice, no certificate data.
3. Open the public address with an unknown kind (`/api/public/<other word>/<the handle>`). Expect: the same standard not-found answer as in step 2, so a prober cannot tell a wrong kind from a wrong handle.
4. Open the public address with a 200-character handle and with an empty handle. Expect: the same not-found answer, no error page.
5. Sign in as the tenant administrator, then repeat step 2. Expect: the same answer (being signed in changes nothing).
6. Look at the response headers of step 1 in the browser developer tools. Expect: no-store, no-referrer and noindex (per the entry; the runner does not check headers).
7. REFUSAL, rate limit: reload the page of step 2 quickly, about thirty times in a minute from one address. Expect: from some point the answer is 429, and it is the same for the real handle and the wrong one. Do this once, from a test address only.

## Cleanup

Nothing is created. If the certificate was issued only for this walk, retire it through the exam application afterwards.

## Not covered

The per-address limit values are not asserted (not read from the code here); `test/letflow/routers/public_read_test.exs` covers them.

# 0096 -- A separate Word-to-PDF converter service for document templates (proof, QA only)

Status: PROPOSED (T-5384, 28 Dec 2026). Step 2 of the document templates design ("Where the PDF comes from", option A,
decided by the chief designer on 28 Dec 2026). **QA only. Production is not approved by this record** and no production
compose file or production setting is changed. The converter is OFF by default.
**SECURITY-REVIEWER sign-off:** required before the converter is turned on anywhere and before the client gets a caller.
The review of T-5385 (28 Dec 2026) signed off starting it on QA with invented data only; T-5386 (29 Dec 2026) makes the
changes its conditions for a caller, real data or production ask for (see "The review's conditions"). **Still required
before any caller ships, as its own step: a security review of the code that CALLS the converter** (permission, tenant
scope, where the tenant id given to the client comes from, what the user is told). T-5386 does not do it.

## The real conversion has NOT been run yet

The image is not on the development host and installing it was out of scope (the host steps are infra's). The client is
proven against a stand-in server, the fill of the two forms is real, and **no PDF has been made by the converter**: Kazakh
glyphs, page count and page breaks of the PDF are open. See "What is open".

## Why a new component

A form is a Word file (the design's one path: data, the active .docx, the filled Word file). PDF must be that same file
converted, so that both formats carry one text. Converting Word needs an office engine on the server. The alternatives
(Word only; keeping the JSON layout for PDF) are the design's options B and C and were not chosen.

## What it is

- Gotenberg 9.17.1 (LibreOffice behind a small HTTP service), image
  `gotenberg/gotenberg:9.17.1@sha256:8772395cc48750c25e42b6b7bc0285bc0b10778a559f55b20d8590c33c6c9277` (the multi-arch index
  digest, read from the registry with `docker buildx imagetools inspect`, not pulled).
- Defined only in `deploy/docker-compose.qa.converter.yml`, an override of the QA compose file, behind the compose profile
  `converter`, so no deploy and no plain `up` starts or pulls it.
- Route used: `POST /forms/libreoffice/convert`, field `files`; health `GET /health`.
- Turned off in it: Chromium, webhooks, download-from-URL, the PDF-engine routes and the generic convert route
  (`API_DISABLE`); all outbound requests of the service (`OUTBOUND_DENY=all`); document macros stay off (the default).

## Network isolation

- The app and the converter share NO network. `converter-relay` (nginx `1.30.9-alpine`, pinned by digest, configured by
  `deploy/converter-relay.conf` only) is on both `converter_app` (with the app) and `converter` (with the converter) and
  forwards TCP to `converter:3000`. A Docker network works both ways, so with one shared network the converter could
  open connections to every port the app container listens on (4000, and the release's epmd and distribution ports,
  which listen on all interfaces and are guarded by the release cookie only). Through the relay a connection the
  converter opens reaches the relay, and so the converter itself, never the app. The relay is a new component; it is
  needed because a compose file cannot make a network one-way.
- Both networks: `internal: true` (no route to the outside), IPv6 off, and
  `com.docker.network.bridge.gateway_mode_ipv4: isolated` (no host address on the bridge).
- `LETFLOW_TRUSTED_PROXIES` must not cover the `converter_app` subnet: nothing behind the relay is a proxy of the app.
- `internal: true` ALONE IS NOT ENOUGH. Measured on the development host (Docker Engine 29.10.1) with a throwaway `alpine`
  container: on a plain internal network the container reached the host's SSH port on the bridge gateway address; with
  `isolated` it reached no host address. Neither way did it reach the internet or resolve an external name.
- `isolated` needs Docker Engine 28 or newer. Infra checks the QA version before enabling; an older engine is not a reason
  to drop the option.
- No port is published: nothing outside the host, and nothing on the host, connects to either. Only the relay shares a
  network with the converter.
- The app keeps its other networks, so its own outbound traffic is unchanged.

## Limits

| Where | Limit | Value |
|---|---|---|
| converter | memory / memory with swap | 1024 MiB / 1536 MiB |
| converter | processor / processes | 1 CPU / 512 |
| converter | time of one request | 60 s (`API_TIMEOUT`) |
| converter | size of one request | 6 MB (`API_BODY_LIMIT`) |
| converter | queued conversions, the running one included | 5 (`LIBREOFFICE_MAX_QUEUE_SIZE`; more answers 429) |
| relay | connections at once, on each of its two networks | 6 |
| relay | bytes per second of one answer | 1 MiB (bounds a non-200 body to about 70 MiB within the client's 70 s) |
| app client | conversions of one tenant at once | 2 (`:max_per_tenant`, application setting; more is `:busy`) |
| converter | capabilities | all dropped, `no-new-privileges` |
| app client | whole request | 70 s (`LETFLOW_PDF_CONVERTER_TIMEOUT_MS`) |
| app client | Word file sent | 5 MiB (`LETFLOW_PDF_CONVERTER_MAX_INPUT_BYTES`) |
| app client | PDF accepted | 20 MiB (`LETFLOW_PDF_CONVERTER_MAX_OUTPUT_BYTES`); covers a 200 or 206 answer only |

All values are first guesses; the real run has to confirm them.

A tenant is bounded in the client, not in the converter: `convert_filled/5` refuses a call without `opts[:tenant]`, and
a slot is a `:global` name of the calling process (freed on success, failure or the caller's death). Several tenants
together can still fill the queue; then the others get 429. The relay's rate limit means a PDF near 20 MiB takes about
20 s to arrive, out of the 70 s of one request.

## No document left behind, none logged

- The converter's root file system is read-only. It can write only to `/tmp` (Gotenberg's working files and the
  LibreOffice profile) and `/home/gotenberg`, both in memory (tmpfs, 256 MiB and 64 MiB, counted in the memory limit).
  Both are emptied when the container stops, an out-of-memory kill of the container included. Core dumps are off.
- What this does not cover: a file can stay IN MEMORY until the container stops if the service does not remove it (for
  example after LibreOffice alone is killed), and memory, tmpfs included, can be written to the host's swap.
- The converter keeps no log at all (`logging: driver: none`), so a failed conversion cannot put document content in
  one. The cost: `docker logs` is empty; the health state (`docker inspect`) and the client's reason code remain. The
  startup messages can be seen in an attached run (step 6). The relay logs connection errors only, never data. The
  client logs the reason and the size.

## A hung converter is restarted

`restart: unless-stopped` alone does not restart an unhealthy container. The healthcheck (every 30 s) counts failures in
a row and at the third kills every process of the container; pid 1 then exits and Docker starts it again. No Docker
socket is given to anything. Not covered: a state in which `/health` still answers (one stuck conversion is ended by
`API_TIMEOUT`), and a container too broken to run the healthcheck.

## The review's conditions (T-5385) and what is left

| Condition or finding | Answer |
|---|---|
| B1 converter-to-app traffic | restricted: the relay, no shared network |
| B2 no document kept | read-only root, working places in memory, no core dump; residue: memory until stop, host swap |
| B3 no content in logs | the converter keeps no log |
| B4 per-tenant bound, hung converter | the client's per-tenant bound; the healthcheck restarts |
| B5 review of the caller | **open**, its own step before any caller ships |
| non-200 body without a cap | bounded by the relay's rate, not by the client; `:httpc` has no cap and the outbound probe (G-06) allows no other client |
| a tenant's PNG/JPEG images reach LibreOffice byte for byte | left: re-encoding images belongs to the template upload check, not to the converter |
| one LibreOffice serves all tenants | left, accepted for this design: one converter per tenant is not affordable; the isolation above limits what a compromised one can do |
| an unknown environment variable may be ignored silently | left to step 6, which checks the effect |

## What data passes through it

The FILLED Word file of one document and the PDF made from it. A labour contract carries personal data (name, IIN,
identity document, addresses, bank account, salary). It goes over plain HTTP on the isolated networks of one host, never
over a public link. The client logs no content (only the failure reason and the size sent), sends the fixed file name
`document.docx`, and nothing is stored by the application. The service is expected to remove its working files after each
request; that is its documented behaviour and was not verified here (see "No document left behind").

**Only engine-written files are sent.** The one public call, `Letflow.Documents.PdfConverter.convert_filled/5`, takes a
template and data, runs `FormTemplate.fill/5` itself (which re-verifies the template by decision 0089 D4 and writes a new
package: no macros, no external relationships, no field codes) and sends that result. No public function sends
caller-supplied bytes. An uploaded file is never passed on as it was uploaded.

## Failure behaviour

| Case | Result of the client |
|---|---|
| switch off (default) | `{:error, :converter_disabled}`, nothing is filled or sent |
| fill refuses the template | the engine's refusal, nothing sent |
| Word file over the limit | `{:error, :input_too_large}`, nothing sent |
| no converter / connection lost | `{:error, :unavailable}` |
| no answer in time | `{:error, :timeout}` |
| no tenant named | `{:error, :tenant_required}`, nothing filled or sent |
| the tenant already has its conversions running | `{:error, :busy}`, nothing filled or sent |
| status other than 200 (429, 400, 503, a redirect, ...) | `{:error, {:converter_status, n}}`; redirects are not followed |
| answer over the limit, or not a PDF | `{:error, :output_too_large}` / `{:error, :not_pdf}` |

## The caller (T-5472, 30 Dec 2026)

The one caller is the print engine, `lib/letflow/documents/form_print.ex::build_marked`, behind the print routes that
exist: the same route, the same permission as the Word print of the form, `format=pdf`. It passes the template and the
data of the Word print to `convert_filled/5`; the tenant is the schema of the authenticated caller. A failed
conversion changes no state of the document (no order marked printed, no print log line). A company copy found
outdated at this print is recorded as at a Word print.

| Result of the client | Answer of the route (422) | The screen |
|---|---|---|
| `:busy` | `pdf_busy` | try again, or save the Word file |
| `:unavailable`, `:timeout`, `:bad_url`, `{:converter_status, n}` | `pdf_unavailable` | try again, or save the Word file |
| `:input_too_large`, `:output_too_large`, `:not_pdf` | `pdf_not_possible` | save the Word file |
| `:tenant_required` | 500 | the general error |

With the switch off every screen and answer is as before (a form printed from a Word template offers Word only,
`pdf_own_template`). With it on, `GET /official-form-templates` also carries `word_pdf: true`, so the screen stops
saying "Word only". The switch is not turned on by T-5472: the security review of this calling code comes first.

## Host steps for infra (QA server only; nothing here was run)

In `/opt/apps/letflow-qa`, after this change is on `main`:

1. `docker version --format '{{.Server.Version}}'` -- must be 28 or newer. Check free memory: the converter may use 1 GiB.
2. `docker compose --project-directory . -f deploy/docker-compose.qa.yml -f deploy/docker-compose.qa.converter.yml --profile converter pull converter converter-relay`
3. `touch deploy/.pdf-converter-on` (keeps the app on the `converter_app` network across CD deploys; the file is untracked).
4. `docker compose --project-directory . -f deploy/docker-compose.qa.yml -f deploy/docker-compose.qa.converter.yml --profile converter up -d converter converter-relay`
5. Recreate the app so that it joins the network:
   `docker compose --project-directory . -f deploy/docker-compose.qa.yml -f deploy/docker-compose.qa.converter.yml up -d --force-recreate app`
6. Verify (below `dc` stands for `docker compose --project-directory . -f deploy/docker-compose.qa.yml -f deploy/docker-compose.qa.converter.yml --profile converter`):
   - `dc ps` shows `converter` `healthy` and `converter-relay` running. A converter that does not start with the
     read-only file system is reported back; `read_only` is not removed on the host.
   - `dc exec converter curl -sS --max-time 5 https://example.com` FAILS; the same towards the host's bridge and public
     addresses (port 22) FAILS.
   - **No way to the app:** `dc exec converter curl -sS --max-time 5 http://app:4000/health` FAILS (the name does not
     resolve), and so does the same with the app's address on `converter_app` (`docker inspect`).
   - **The relay:** `dc exec app` runs `bin/letflow rpc ':inets.start(); IO.inspect(:httpc.request(~c"http://converter-relay:3000/health"))'`
     and shows status 200.
   - `dc run --rm converter` (attached, Ctrl-C to end): the startup messages name no rejected or deprecated setting.
     The disabled routes (chromium, convert, pdf, webhook, download-from) do not work.
   - **No log:** `docker logs` of the converter answers that the logging driver does not support reading.
   - **No file left:** after a successful conversion, after a failed one (send a damaged file) and after
     `docker kill` followed by the automatic or manual start, `dc exec converter ls -R /tmp /home/gotenberg` shows no
     `.docx` or `.pdf`. After an out-of-memory kill (`docker inspect` shows `OOMKilled`) the same. Note whether the host
     has swap.
   - **Restart when hung:** `dc exec converter sh -c 'kill -s STOP $(pgrep -o gotenberg)'` (or any way to stop the service
     answering); within about 2 minutes `docker inspect -f '{{.RestartCount}}'` has grown and the container is healthy.
7. Do **not** set `LETFLOW_PDF_CONVERTER_ENABLED` for the proof: the proof script passes the switch itself. Since T-5472
   the print routes call the client, so setting it offers PDF to users: not before the security review of that code.

Roll back: remove `deploy/.pdf-converter-on`, `... --profile converter rm -sf converter converter-relay`, recreate the app.

## The proof run (`scripts/print_converter_proof.exs`)

The converter has no published port, so the script runs where it can reach the relay: a throwaway container attached to
`<project>_converter_app` with the repository and an Elixir toolchain, or a development host with the same image started for
the test with a port bound to `127.0.0.1`.

```
PROOF_OUT=<dir> PROOF_CONTRACT=<contract.docx> PDF_CONVERTER_URL=http://converter-relay:3000 \
  MIX_ENV=test mix run --no-start scripts/print_converter_proof.exs
```

It fills the labour contract (the file is given by path and is not committed) and Z-2 in ru and kk from the system's
starter, with invented data, writes `.docx`, `.pdf`, one PNG per page and `report.txt`.

## What is open

- The real conversion: every Kazakh glyph drawn (look at the PNGs: text extraction proves only the character mapping), the
  page count, the fonts substituted. The contract asks for Times New Roman and others; the image ships Liberation,
  Carlito, DejaVu and Noto and no Microsoft core fonts (read from the project's Dockerfile, not from the pulled image), so
  line and page breaks can differ from Word.
- Page breaks against Word cannot be measured without Word. The contract file records 13 pages and 33
  `lastRenderedPageBreak` marks for the unfilled text as Word last saved it; a person with Word compares the filled
  `.docx` with the PDF page by page.
- Whether `API_DISABLE` and `OUTBOUND_DENY` are accepted as written and whether the image runs with all capabilities
  dropped and a read-only root file system: seen at the first start (step 6).
- Nothing of T-5386 has run against the real images: the relay configuration, the network separation, the tmpfs, the
  absence of a log and the restart are pinned by tests on the files only, apart from the healthcheck script, which the
  tests run against a stand-in. Step 6 proves them.
- Found while filling the contract file: it is REFUSED by the upload check (`forbidden_part`, `custom_xml`) because of
  Word's `customXml` parts, and `signer_preamble.kk` / `.ru` are names the form does not know (they print blank). The proof
  removes the `customXml` parts in memory. T-5358, which ships the file, has to settle both.

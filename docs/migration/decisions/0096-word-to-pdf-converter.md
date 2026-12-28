# 0096 -- A separate Word-to-PDF converter service for document templates (proof, QA only)

Status: PROPOSED (T-5384, 28 Dec 2026). Step 2 of the document templates design ("Where the PDF comes from", option A,
decided by the chief designer on 28 Dec 2026). **QA only. Production is not approved by this record** and no production
compose file or production setting is changed. The converter is OFF by default.
**SECURITY-REVIEWER sign-off:** required before the converter is turned on anywhere and before the client gets a caller.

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

- Network `converter`: `internal: true` (no route to the outside), IPv6 off, and
  `com.docker.network.bridge.gateway_mode_ipv4: isolated` (no host address on the bridge).
- `internal: true` ALONE IS NOT ENOUGH. Measured on the development host (Docker Engine 29.10.1) with a throwaway `alpine`
  container: on a plain internal network the container reached the host's SSH port on the bridge gateway address; with
  `isolated` it reached no host address. Neither way did it reach the internet or resolve an external name.
- `isolated` needs Docker Engine 28 or newer. Infra checks the QA version before enabling; an older engine is not a reason
  to drop the option.
- No port is published: nothing outside the host, and nothing on the host, connects to it. Only the app container joins the
  network. The converter is on no other network.
- The app keeps its other networks, so its own outbound traffic is unchanged.

## Limits

| Where | Limit | Value |
|---|---|---|
| converter | memory / memory with swap | 1024 MiB / 1536 MiB |
| converter | processor / processes | 1 CPU / 512 |
| converter | time of one request | 60 s (`API_TIMEOUT`) |
| converter | size of one request | 6 MB (`API_BODY_LIMIT`) |
| converter | waiting conversions | 5 (`LIBREOFFICE_MAX_QUEUE_SIZE`; more answers 429) |
| converter | capabilities | all dropped, `no-new-privileges` |
| app client | whole request | 70 s (`LETFLOW_PDF_CONVERTER_TIMEOUT_MS`) |
| app client | Word file sent | 5 MiB (`LETFLOW_PDF_CONVERTER_MAX_INPUT_BYTES`) |
| app client | PDF accepted | 20 MiB (`LETFLOW_PDF_CONVERTER_MAX_OUTPUT_BYTES`) |

All values are first guesses and are settings; the real run has to confirm them. A read-only root file system is not set:
whether the image runs that way is not verified.

## What data passes through it

The FILLED Word file of one document and the PDF made from it. A labour contract carries personal data (name, IIN,
identity document, addresses, bank account, salary). It goes over plain HTTP on the isolated network of one host, never
over a public link. The client logs no content (only the failure reason and the size sent), sends the fixed file name
`document.docx`, and nothing is stored by the application. The service is expected to remove its working files after each
request; that is its documented behaviour and was not verified here.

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
| status other than 200 (429, 400, 503, a redirect, ...) | `{:error, {:converter_status, n}}`; redirects are not followed |
| answer over the limit, or not a PDF | `{:error, :output_too_large}` / `{:error, :not_pdf}` |

No caller exists yet: no screen, menu, route or print behaviour changes. A later step decides what a user is told
(until then a form printed from a Word template offers Word only).

## Host steps for infra (QA server only; nothing here was run)

In `/opt/apps/letflow-qa`, after this change is on `main`:

1. `docker version --format '{{.Server.Version}}'` -- must be 28 or newer. Check free memory: the converter may use 1 GiB.
2. `docker compose --project-directory . -f deploy/docker-compose.qa.yml -f deploy/docker-compose.qa.converter.yml --profile converter pull converter`
3. `touch deploy/.pdf-converter-on` (keeps the app on the converter network across CD deploys; the file is untracked).
4. `docker compose --project-directory . -f deploy/docker-compose.qa.yml -f deploy/docker-compose.qa.converter.yml --profile converter up -d converter`
5. Recreate the app so that it joins the network:
   `docker compose --project-directory . -f deploy/docker-compose.qa.yml -f deploy/docker-compose.qa.converter.yml up -d --force-recreate app`
6. Verify:
   - `docker compose ... --profile converter ps converter` shows `healthy`;
   - `docker compose ... --profile converter exec converter curl -sS --max-time 5 https://example.com` FAILS;
   - the same towards the host's bridge and public addresses (port 22) FAILS.
7. Do **not** set `LETFLOW_PDF_CONVERTER_ENABLED` for the proof: the proof script passes the switch itself. Nothing calls the
   client, so setting it changes nothing today.

Roll back: remove `deploy/.pdf-converter-on`, `... --profile converter rm -sf converter`, recreate the app.

## The proof run (`scripts/print_converter_proof.exs`)

The converter has no published port, so the script runs where it can reach the network: a throwaway container attached to
`<project>_converter` with the repository and an Elixir toolchain, or a development host with the same image started for
the test with a port bound to `127.0.0.1`.

```
PROOF_OUT=<dir> PROOF_CONTRACT=<contract.docx> PDF_CONVERTER_URL=http://converter:3000 \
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
  dropped: seen at the first start.
- Found while filling the contract file: it is REFUSED by the upload check (`forbidden_part`, `custom_xml`) because of
  Word's `customXml` parts, and `signer_preamble.kk` / `.ru` are names the form does not know (they print blank). The proof
  removes the `customXml` parts in memory. T-5358, which ships the file, has to settle both.

# BP-STOCK-11: count paperwork acceptance boundary (T-3776)

Design only; no QA call or preflight is authorized in this task (D-194, task instruction).
The runner scenario is **planned**, not live acceptance evidence. The process remains implemented:
its routes and tests exist. Printing is a read-only function used by the commission's count process,
not a new approval process. No product code, role grant, stock posting or production policy changes.

Source checked at origin/main `6b7d40dfc`: REQ-719 and REQ-736 in `docs/requirements.yaml`;
decision 0079 sections 2, 9, 10; `docs/assets/kz-forms-mapping.md` section 6.1;
the router's paperwork/print handlers, CountPaperworkSource and the three router test files cited in the scenario.
The T-3741 branch and backlog page were unavailable in git. Its full page was recovered from that task's
write-step log into the T-3776 task folder. The relevant row says:
“BP-STOCK-11 | Runner scenario: count paperwork and Inv-10 / Inv-18 print ...
needs an issued count; reuse the BP-STOCK-09/10 fixture [assumed].”

EXPECTATION CORRECTIONS: 4 — unknown kind is 404, not 422; official forms support ru/kk and PDF/DOCX,
not the plain-paperwork language/format combination; BP-10 does not yet provide a reusable completed fixture;
authentication refusals compare the error/detail fields produced by AuthPipeline, not problem-document fields.
The map row now separates the two print contracts. No UI labels or fixed document numbers are asserted.

Prerequisite to queue: **repeatable completed-count fixture and reset for BP-STOCK-11**.
`BP-10-formal-count-order.json` blocks opening through posting on missing relative-time support;
`second_place.json` provides only a location and link. The read-only scenario instead selects one posted count
at run time and checks that all three issued document identifiers exist. Its environment blocker stays until
the fixture is delivered and verified; empty data fails the precondition. Keep the selected fixture unchanged.

Remaining runner task: **binary download assertions and artifact capture**. `http_call` in
`scripts/uat/runner.py` discards headers and decodes bytes with replacement; `run_assertions` checks status
and JSON only. HTTP 200 does not prove file validity, signature lines, language, quantities or printed layout.
The scenario therefore makes only availability claims. After runner support or in a separate authorized manual
acceptance, download the same count's order, sheet and differences in xlsx and plain PDF; open each file,
compare its number and quantities with that count's issued version, and inspect the signer lines. Open Inv-10
and Inv-18 in PDF and DOCX in ru and kk; check form code, language, commission and readable page layout.
Use that count's runtime values, not fixed quantities. No such inspection was performed in this task.

The practice named for D-251 is ISO 9001 documented-information control: distinguish issued records from
working data and retain checkable evidence. This is a design rationale, not a certification claim.
Existing customization points are tenant time zone (`CountPaperworkSource.zone/1`), print language and
per-company active DOCX templates (`FormPrint.build/5`, decision 0089). This task configures none of them.
The platform's shipped templates remain the default; no customer-specific code fork is introduced.

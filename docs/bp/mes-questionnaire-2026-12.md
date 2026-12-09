# MES: the owner's filled electronics questionnaire (RU, 16 questions) against the BP-MES rows and the MES backlog

Written 2026-12-08 (T-4267), docs only, trunk c7857be52. Source of the answers: the owner's filled questionnaire, sheet "Вопросы", column E (answer) and F (comment); the file stays outside the repositories and is read in place. Answers are quoted short and as the owner wrote them. The questions are the ones of `docs/design/mes/04-electronics-questionnaire-and-sketch.md` (Part A, same 16 numbers).

What is compared:
- BP rows: `docs/bp/mes.json` (BP-MES-01 to BP-MES-10; BP-MES-10 is the MES-S2 posting guard, `docs/bp/mes.json:448`).
- Backlog: the build plan `docs/design/mes/13-phase1-plan.md` (tasks U1..U3, L1, L2, S1, S2, M1..M11; S2 at line 44) and `docs/bp/backlog-sharpened-mes.md`. The files `docs/backlog-ranked.md` and `docs/backlog-candidates-mes.md` named in the task are NOT in the tree on this trunk (`git ls-files | grep -i backlog` lists only `docs/bp/backlog-sharpened-*`), so they were not read.
- The electronics phase of the roadmap: `docs/design/mes/07-roadmap-and-pilot.md:156-169` (phase 5, "Discrete / electronics", waits for questions Q7, Q8, Q9; line 66: "Electronics serial tracking: Facts missing (part 4)").

Main finding in one paragraph: every BP-MES row and every backlog task so far is the BATCH shape (recipe, work order, batch, QC sample, batch report; plan section 3). The owner makes DISCRETE units with a serial number (boards, devices, cabinets, systems). Nothing in the rows is wrong, but what the owner asked is mostly not covered: the lot hold (BP-MES-09, BP-MES-10) and the printable record idea (BP-MES-08) are reused, the rest is new. No BP row is made WRONG by an answer, so no row is edited here.

## (a) Answer by answer

CONFIRMS = an existing row or task fits; CHANGES = the row or task needs another shape; ADDS = new, no row.

| Q | The owner's answer, short | Effect | Row or backlog item |
|---|---|---|---|
| 1 | Boards and finished devices in a case; devices go into cabinets, cabinets and peripherals make a PAGA/PA system; about 20 products, 3-5 variants each; "a huge number" of system variants | ADDS | new: product structure of three levels (board, device, cabinet, system); batch model of BP-MES-06..08 has one level |
| 2 | Up to 1 system or 10 devices a day; orders up to ten cabinets; stage A 0.5 cabinet per shift, stage B-C 6-8 cabinets a month; minimum order not defined | CONFIRMS | low volume: one document per unit is fine; no volume driver; ("not defined" goes to section c) |
| 3 | One building, one line of 6 posts; stage A two work posts and two stores; stage C: SMT done on a rented Eltex line outside | ADDS | new: a subcontractor step whose lots and records come back (see b); posts as places: `locations` module (existing), no row |
| 4 | 6 posts: 1 stores with IQC, 2 device assembly and flashing, 3 device test, 4 cabinet assembly, 5 cabinet and system programming and test, 6 finished goods store and packing; SMT, reflow, AOI off the line at the rented equipment | ADDS | new: routing of posts with a result at each post; BP-MES-10 hold rule fits post 1 (IQC) |
| 5 | The planner creates the order; one route for all items of a product; orders can be split or joined | CHANGES | BP-MES-06/plan M3 "work order and batch record": order is made by a person (planner), not ERP; fixed route per product; split and join of orders is new (plan M3 has a status flow only) |
| 6 | BOM in Excel at first, wanted in the system; BOM changes; revisions per product; analogues allowed, with a list | CHANGES | plan M2 "recipe and recipe version" is the closest; needs: BOM import from Excel, revision per product, approved analogue list (AVL); new |
| 7 | Every item has its own serial number; the independent QC (ОТК) assigns it at the final test; label printed at the end; serials on boards and on devices; no panels | ADDS | new: serial unit record; serial assigned by a role at a step; label print at the end; no panel logic needed |
| 8 | Must know which component lot went into which item, for ALL components; reels and trays marked with 2D code | CHANGES | plan M7 "trace forward and backward" is for batch lots; here it is lot-to-serial for every component, with scan of a 2D code; BP-MES-09 lot status confirmed as the receiving part |
| 9 | Tests per stage: A functional test of each cabinet and FAT incl. amplifiers on 70/100 V load equivalents; B device test after flashing (power, current, network, audio, buttons, indicators); C AOI and first article at Eltex, X-ray if needed, board tests; output is a protocol pass/fail with measurements, remarks, bound to the serial | ADDS | BP-MES-07 (QC sample with result lines and limits, decision) is the nearest: result lines with limits fit measurements; but it is bound to a batch, here to a serial; test protocol per serial is new |
| 10 | Test benches, PCs, Ethernet/PoE, flashing adapters, meters, oscilloscope, harness testers; at Eltex paste printer, placer, oven, AOI; brands, interfaces, IPC-CFX or SECS/GEM not confirmed | CONFIRMS | roadmap: manual entry first, machine feed later (`07-roadmap-and-pilot.md:66`); no machine connection now |
| 11 | Isolate the item and register a nonconformance (NCR); re-check after allowed rework; the independent QC releases after a good re-check and closed critical NCRs; SMT repair at Eltex by agreed rules | ADDS | new: NCR register. Related: BP-MES-09 (hold until quality releases) confirms the release idea; plan M9 "deviation record" is the closest; an NCR on a serial is new |
| 12 | ERP, PLM, store system, quality system, test base: not defined; BOM in Excel at first; quality forms F-01..F-22 and electronic registers planned; head company uses 1C ERP; exchange formats not defined | ADDS | new: ERP exchange with 1C (formats open); no integration row exists |
| 13 | Industrial PAGA systems; medical, car, air, defence not confirmed; ISO 9001 planned within a year; a change and deviation log planned; e-signature and retention years not defined | CONFIRMS | ISO 9001:2015 clauses 8.6 and 8.7 are already the base of BP-MES-09 (`docs/bp/mes.json:443`); signature and retention: plan M9 has "signature object with meaning text"; years open |
| 14 | One shift of 8 h, 5 days; 1 assembler, 2 engineers, 1 storekeeper, production head, 1 accountant; final release by the independent QC; Wi-Fi at the posts; laptops, scanner, QR printer to be bought; interface RU main, EN second, KK if possible | CHANGES | plan M10 roles are operator, shift lead, QC analyst, QA releaser: the owner's roles are assembler, engineer, storekeeper, production head, independent QC; mapping needed. Languages: not checked against the web catalog here; scanner and QR printer are new needs |
| 15 | Current way of record keeping not confirmed; planned: route sheets, QC journals, electronic registers; proposed success: from the serial number restore the chain order, kit, test protocol, QC decision and shipment | ADDS | the success chain is a trace test for a future UAT scenario (plan X2 covers lots only); "shipment" has no row in MES |
| 16 | Management approves launch, funding and stage changes; A 02.11.2026-31.05.2027, B June-Dec 2027, C Jan-Jul 2028; who approves the choice of the system, budget, alternatives: not defined | CONFIRMS | timing only; stage A is first, so stage-A needs come first (section b) |

## (b) New needs found

Each need has the answer that shows it. "Covered" means a BP row or backlog task already exists.

| # | Need | Answer | Covered? |
|---|---|---|---|
| N1 | Six posts, post 1 is a store with incoming quality control (IQC): received lots wait in quarantine until released | Q4 | Yes in part: BP-MES-09 (lot hold) and BP-MES-10 (posting guard, planned); the IQC task itself (a person checks and releases a lot at receipt) has no row |
| N2 | Serial number per board and per device, assigned by the independent QC at the final test; label printed at the end; no panels | Q7 | No |
| N3 | Product structure: board, device, cabinet, system built from devices and peripherals; system variants are many | Q1 | No |
| N4 | Lot traceability for ALL components: lot to serial, forward and backward; reels and trays with 2D codes read by a scanner | Q8, Q14 | Partly: lot object exists (BP-MES-09); plan M7 trace is batch-shaped; 2D scan is new |
| N5 | BOM kept in Excel first and wanted in the system; revision per product; list of approved analogues (AVL); firmware version recorded per unit | Q6 | No (plan M2 is a recipe) |
| N6 | NCR register: isolate, record, rework, re-check, release by the independent QC, closed critical NCRs as a release condition | Q11 | No; plan M9 deviation is close |
| N7 | Test protocol per serial with measurements, remarks and pass/fail; test types differ by stage (cabinet FAT, device function test, board AOI and first article) | Q9 | Partly: BP-MES-07 result lines with limits |
| N8 | Subcontractor stage C: SMT, reflow and AOI at the rented Eltex line; lots, records and repair rules must come back from the subcontractor; record retention to be fixed in the contract | Q3, Q4, Q13 | No |
| N9 | Planner creates and may split or join orders; one fixed route per product | Q5 | No (plan M3 is a status flow) |
| N10 | Interface languages: RU main, EN second, KK if possible | Q14 | Not a MES row; to check against the web catalog |
| N11 | Wi-Fi at the posts, laptops, a scanner, a QR label printer | Q14 | No; print and scan devices are an installation matter |
| N12 | 1C ERP in the head company, exchange formats not defined | Q12 | No |
| N13 | Final release (of an order or a lot) by the independent QC as a role, separate from production | Q11, Q14 | Partly: BP-MES-07 decision and plan M10 QA releaser |
| N14 | Success test: from a serial number rebuild the chain order, kit, test protocol, QC decision, shipment | Q15 | No (the trace route M7 is batch-shaped; shipment is outside MES) |
| N15 | Two stage-A work posts and two store zones; stage B-C posts as places | Q3 | Places exist in `locations`; not a MES row |

Not needed (confirmed): panels (Q7), live machine feeds now (Q10), speed or volume engineering (Q2).

Which row is touched, summed up: BP-MES-09 and BP-MES-10 CONFIRMED and used at post 1; BP-MES-07 partly reusable; BP-MES-06 and BP-MES-08 (batch consume and produce, batch report) are batch-only and do not fit a serial unit as they are. A discrete (serial) stream is a separate design: the phase 5 of the roadmap, which was waiting for exactly these answers (`docs/design/mes/07-roadmap-and-pilot.md:169`). That roadmap item can now be sized.

## (c) Open questions for the owner

These are the cells that say "not defined" or "not confirmed", turned into questions the owner can answer in one line.

1. Where and in what form are production records kept today (paper, Excel, another system), and what is the main problem now?
2. How many times may one item be sent to repair before it is scrapped?
3. Who may write an item off as scrap?
4. Do any customers require an electronic signature, and how many years must records be kept?
5. What must be exchanged with 1C ERP (orders, stock, BOM, finished goods), in which direction, and in which file format?
6. Who approves the choice of the production accounting system, is there a budget, and what is the target date?
7. How is success measured after six months, and from which date do the six months start?
8. In what format does a test bench give its result today (file, database, only pass/fail), where is it kept and how big is one result?
9. What is the minimum order size, and how many items per model per day?
10. Which makes and interfaces do the SMT line at Eltex and the test instruments have, and what records will Eltex hand back for each lot?

Other cells that say "not defined" are covered by the list above: change frequency of the BOM (Q6, minor, the BOM "changes"), the order of use of in-circuit test (Q9), the mandatory reason code for rework (Q11), who releases an order in the IT system (Q14 comment).

## Path

`docs/bp/mes-questionnaire-2026-12.md`

# Maintenance: the preventive plan chain (M-6 .. M-10), business-process rows

PM order 7 Dec 2026, owner decisions D-269, D-244, D-243. Docs only: this page and the rows
BP-MAINTENANCE-24..31 of `docs/bp/maintenance.json` (generated view: `docs/bp/maintenance.md`) exist so that the
build tasks can name a BP id. Nothing here is built; every row is `planned`, every new function, route and screen
is marked "(planned)". Read on main 7 Dec 2026 (`origin/main` at the merge of this branch); the cited code lines were
opened and are checked by `check_catalog.py` (file exists, line inside the file).

Sources read in full: `docs/cmms-state-and-preventive-schedule.md` (T-3653), `docs/backlog-candidates-maintenance.md`
(rows M-6..M-10), `docs/backlog-candidates-master.md` (M-21 and owner question 2), `docs/backlog-ranked.md` section 5
(all in the team repository, not in the product tree).

## Common practice (D-251, D-252)

CORE: equipment classes; preventive work as periodic work types per class; one order per due date; work of several
periods grouped into one visit or kept apart. Sources (clause and page numbers UNVERIFIED, not opened in this step):
EN 13306:2017 maintenance terminology; Moubray, *Reliability-centered Maintenance*, 2nd ed. 1997.
TENANT CUSTOMIZATION: the classes, work types and periods, the combine mode, the caps, the horizon, the sweep flag.
Upgrade-safe: all of them are data or module settings.

## The hard requirement (owner D-269) in every plan row

A plan holds DIFFERENT TYPES OF WORK with DIFFERENT PERIODS. A per-company setting `combine_mode` says what happens
when two works fall on one date: **absorb** (the longer work includes the shorter: one visit, one order) or
**add_up** (both are done: one order per work). Both modes by configuration (BP-MAINTENANCE-25, read by the sweep
BP-MAINTENANCE-27 and shown in the plan preview).

## Rows and sides of the rule (D-223)

| Row | Item | Human or machine | Notes |
|---|---|---|---|
| BP-MAINTENANCE-24 | M-6 class + plan template + card link + order fields | human (planner) | one deliverable with M-21 of the master page |
| BP-MAINTENANCE-25 | D-269 combine setting | human (admin) | travels in the M-6 build |
| BP-MAINTENANCE-26 | M-7 B period plans, caps, last-period rule | human actions + function | one order per period; the long-stop rule (D-244 b); built in T-4227 (REQ-916): `Plans.run/2`, `POST /plans/run`, `PUT /classes/:id/plan`
| BP-MAINTENANCE-27 | M-7 C daily sweep | machine, listed for audit and security | scheduled start path, SECURITY-REVIEWER gate; built in T-4228 (REQ-922): `MaintenancePlanSweep.run/2` |
| BP-MAINTENANCE-28 | M-8 meter reading on the phone | human (technician) | narrow atom `MaintenanceMeterReadingEnter`; backend built in T-4229 (REQ-923: `Meters`, four routes), phone sheet in T-4958 and web tab in T-4998; the technician grant is not built |
| BP-MAINTENANCE-29 | M-9 planner moves the due date | human (planner) | audit row, this date only by default |
| BP-MAINTENANCE-30 | M-10 calendar of due work | human (read-only) | after M-7 and the shared calendar component |
| BP-MAINTENANCE-31 | security row of the chain | - | cases ride in the build tasks |

## Open points for the owner (flagged, with a recommendation)

1. **Home of the class** (open question 2 of the master page): this page recommends the **maintenance module**
   (the class carries work types and periods; maintenance already depends on assets, the assets card knows nothing of
   maintenance, `priv/modules/assets/entity_definitions/assets_card.json`); the card-to-class link is then kept by
   maintenance, not as a column of the assets card. The backlog row M-6 names a card field `maintenance_class_id`; if the
   owner chooses assets, the link becomes that field and assets gains a reverse knowledge of maintenance.
2. **ADD UP shape**: two orders (recommended: the unique due key, the caps and the closing stay per work) or one order
   with two checklists.
3. **Default combine mode** of a new tenant: this page proposes ABSORB (UAT assumption, to be confirmed by the process owner).
4. **Calendar component**: `git ls-files web/src | grep -i calendar` finds no shared calendar component on this
   branch (only the date-picker popup in `web/src/components/ui/DateField.tsx`); the backlog says T-3703 is merged.
   UNVERIFIED; the build task of M-10 checks it first.
5. "This date only" as the default of a due-date move (open point 1 of T-3653 section 7) and who edits plans (point 2).

## Walkthrough scripts (design only, `.json.draft`, kept out of the dry-run set)

`test/uat/processes/BP-MAINTENANCE-24-class-and-period-plan.json.draft`,
`BP-MAINTENANCE-27-sweep-absorb-and-add-up.json.draft`, `BP-MAINTENANCE-28-meter-reading-technician.json.draft`.
Routes and bodies are PROPOSED. Actor gap: the roster has no technician login holding only the meter atom; the
build task of M-8 must add one (BLOCKED-by-environment until then). The sweep walk needs a test hook that runs the
sweep for one tenant (named `plans/sweep-now` in the draft; the build task decides the real shape).

## Build tasks in chain order (for the operator to queue, each `after` the one before; pin-heavy, never two at once)

1. `feat(maintenance): equipment class, plan template, combine setting, card link and order fields (M-6, M-21; BP-MAINTENANCE-24, -25)`: needs the owner's answer on the home of the class.
2. `feat(maintenance): period plans, one order per period, caps and the last-period rule (M-7 B; BP-MAINTENANCE-26)`
3. `feat(maintenance): daily plan sweep with the combine mode, scheduled start path (M-7 C; BP-MAINTENANCE-27, -31)`: security review.
4. `feat(maintenance): meter readings by hand, atom MaintenanceMeterReadingEnter, phone sheet (M-8; BP-MAINTENANCE-28)`: about 15 pin files.
5. `feat(maintenance): planner moves the next due date with an audit row (M-9; BP-MAINTENANCE-29)`
6. `feat(maintenance): read-only calendar of due work on the shared components (M-10; BP-MAINTENANCE-30)`: after 3 and the calendar component.

Each task also needs its `requirement` entry first (the rows say "no REQ entry on main yet"); the planner is off, so the
operator queues them by hand.

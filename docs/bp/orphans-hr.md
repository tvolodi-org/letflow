# Orphans of the area hr

Items of `python3 scripts/uat/bp_inventory.py hr` that no business process task of `docs/bp/hr.json`
names. Not deleted and not judged here: the owner sees this list.

T-4776 (HR slice 9, H9-1) opened the file: the map of the area names every route of the HR module
except the six of the timesheet month (slice H6, `docs/bp/hr/h6-timesheet.md`), whose design page
names no row of the map. The screen of the timesheet exists and uses those routes
(`web/src/modules/hr/TimesheetPage.tsx`), but no business-process row of the area names them, so
they are the orphans of the area until the rows of that slice are written.

T-4828 (P-05) added the sixth: the history of the month was named by no row of the area -- the
print row of the hiring documents (BP-HR-35) held it as the only cover of the route, which is not
what that row is about, so the route came here where its five siblings are.

Checked with `python3 scripts/uat/check_catalog.py hr` (COVERAGE hr: 86/86 = 100.0%: the two web
screens of the last two rows are the items the area-only run could not cover before this table
named them). The all-areas run `python3 scripts/uat/check_catalog.py` prints the same
"COVERAGE hr: 86/86 = 100.0%" and passes.

| function | file:line | what it does | history | why it exists | proposed action |
|---|---|---|---|---|---|
| POST /api/v1/modules/hr/timesheets/:year/:month/corrections | lib/letflow/modules/hr/router.ex::POST /api/v1/modules/hr/timesheets/:year/:month/corrections | writes the corrections of the cells of one open month of the timesheet | T-4412 (HR slice H6, `docs/bp/hr/h6-timesheet.md`), the timesheet of the tenant | the officer corrects a cell of the month; no business-process row of the area names the route yet | give a process |
| DELETE /api/v1/modules/hr/timesheets/:year/:month/corrections/:id | lib/letflow/modules/hr/router.ex::DELETE /api/v1/modules/hr/timesheets/:year/:month/corrections/:id | removes one correction of the cells of a month | T-4412 (HR slice H6, `docs/bp/hr/h6-timesheet.md`), the timesheet of the tenant | a correction the officer made by mistake is removed; no business-process row of the area names the route yet | give a process |
| POST /api/v1/modules/hr/timesheets/:year/:month/reopen | lib/letflow/modules/hr/router.ex::POST /api/v1/modules/hr/timesheets/:year/:month/reopen | reopens a closed month of the timesheet | T-4412 (HR slice H6, `docs/bp/hr/h6-timesheet.md`), the timesheet of the tenant | a closed month is reopened with a reason; no business-process row of the area names the route yet | give a process |
| GET /api/v1/modules/hr/timesheets/print-empty | lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/timesheets/print-empty | prints the empty form of a timesheet (the officer's blank copy) | T-4412 (HR slice H6, `docs/bp/hr/h6-timesheet.md`), the timesheet of the tenant | the empty print of every HR form; no business-process row of the area names the route yet | give a process |
| GET /api/v1/modules/hr/timesheets/:year/:month/print | lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/timesheets/:year/:month/print | prints the timesheet of one month | T-4412 (HR slice H6, `docs/bp/hr/h6-timesheet.md`), the timesheet of the tenant | the officer prints the sheet of the month; no business-process row of the area names the route yet | give a process |
| GET /api/v1/modules/hr/timesheets/:year/:month/history | lib/letflow/modules/hr/router.ex::GET /api/v1/modules/hr/timesheets/:year/:month/history | reads the history of the changes of one month of the timesheet | T-4412 (HR slice H6, `docs/bp/hr/h6-timesheet.md`), the timesheet of the tenant | the officer reads who changed the month and when; no business-process row of the area names the route yet | give a process |
| hr | web/src/modules/hr/hrRoutes.tsx::hr | the menu entry of the HR module of the web | T-4412 (HR slice H6, `docs/bp/hr/h6-timesheet.md`), the timesheet of the tenant | the officer reaches the HR screens; no business-process row of the area names the screen (the all-areas run names it through a row of another area) | give a process |
| timesheets -> TimesheetPage | web/src/modules/hr/hrRoutes.tsx::timesheets -> TimesheetPage | the screen of the timesheet month | T-4412 (HR slice H6, `docs/bp/hr/h6-timesheet.md`), the timesheet of the tenant | the officer reads the timesheet of the month; no business-process row of the area names the screen (the all-areas run names it through a row of another area) | give a process |

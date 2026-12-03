# Maintenance area: common practice, sources, CORE and TENANT CUSTOMIZATION

Companion of `docs/bp/maintenance.md` (T-3896, BA, 3 Dec 2026, docs only; no status changed). The map file
`maintenance.md` is generated from `maintenance.json` by `scripts/bp/bp_doc.py` and a hand edit fails
`bp_doc.py --check`, and the JSON has no field for this text; so the section lives here, beside it. Adding a
rendered section is a change of the generator (a tool task), not made here.

Revision read: origin/main as merged into branch team/T-3896 on 3 Dec 2026. Every `file:line`-style claim
below names the file; the line is the symbol named next to it (grep it; lines move).

## Common practice and sources

The area is a small computerised maintenance management (CMMS) slice: a fault is reported (work request), a
work order is made, a technician is assigned and reports the work done, a supervisor closes the order, with a
numbered record and an audit trail at each step. The practice it follows:

1. **Asset management and the maintenance record.** ISO 55000:2014 (asset management, overview and vocabulary)
   and ISO 55001 (requirements): decisions and work on an asset are planned, recorded and traceable to the
   asset. Clause numbers: UNVERIFIED (not opened in this session); none are claimed.
2. **Maintenance terminology and the work-order lifecycle.** EN 13306:2017 (maintenance terminology): the
   vocabulary of corrective maintenance (fault, corrective maintenance, maintenance task, work order). Clause
   numbers: UNVERIFIED.
3. **Corrective-maintenance workflow: request, order, execute, close.** Palmer, R. D., *Maintenance Planning
   and Scheduling Handbook* (McGraw-Hill, several editions; edition UNVERIFIED): the work request, planned
   order, execution and close-out with a completion report, with the approver separate from the executor.
4. **Records.** ISO 9001:2015 clause 7.5 (documented information): records are identified, retained and
   protected from change. The clause number is cited from memory: UNVERIFIED.

Two recognised sources are named (ISO 55000 and EN 13306); the others are supporting. None was opened here, so
all clause-level claims stay UNVERIFIED and no clause number is relied on.

Where the code follows the practice (read from the code):
- numbered request `WR-<year>-<6 digits>` and an order, `lib/letflow/modules/maintenance/requests.ex` moduledoc;
- the request states `new`, `ordered`, `rejected` (`@statuses`, requests.ex); the order states `open`, `in_work`,
  `done`, `closed`, `cancelled` (`@statuses`, orders.ex);
- a closed order is never changed again, a correction is a new order (orders.ex moduledoc);
- the technician (addressed user) completes the work task, the administrator closes it
  (`priv/modules/maintenance/generate_pack.exs`, nodes `maintenance_work` and `maintenance_close`);
- an audit entry for created and rejected requests (requests.ex moduledoc).

Where it does not (gaps, stated plainly): no preventive maintenance or schedule, no spare-parts consumption, no
failure codes or downtime time, no norms or readings (D-224/D-225: designed at the CMMS design moment, not
now). Not claimed anywhere in the map. UNVERIFIED whether the books require failure codes in a first slice.

## CORE and TENANT CUSTOMIZATION per process

Rule (D-251/D-252): the core follows the books; tenant customization is the preferred route. "What a tenant
may change today" is stated only where a setting, template or definition is found in the code; where none is
found it says so and gives the three options: (A) a customization point, (B) a module setting, (C) a core
change. Anything flagged OWNER needs the owner's decision.

| process | CORE (as in the books) | what a tenant may change today | what it cannot, and the options |
|---|---|---|---|
| BP-MAINTENANCE-01 report a fault | a numbered request with asset, description and urgency | nothing found in code (no setting) | urgency list is fixed `low normal urgent` (`@urgencies`, requests.ex): A) per-tenant list of urgencies, B) module setting, C) core change; preferred A or B. OWNER if a tenant needs a priority scheme from the books (e.g. a 4-level priority) |
| BP-MAINTENANCE-02 photos | evidence of the fault attached to the request | nothing found | cap 5 photos, purpose `photo` (photos.ex moduledoc, `Letflow.Attachments.Owners`): B) a module setting for the cap; a limit is a core rule of the attachment service today |
| BP-MAINTENANCE-03 review, reject | a request is reviewed and rejected with a reason | nothing found | statuses fixed (`@statuses`, requests.ex): C) core change; no tenant need known; not flagged |
| BP-MAINTENANCE-04 create a work order | an order for one asset, from a request or directly | nothing found | none known; the order numbering and fields are core |
| BP-MAINTENANCE-05 assign | the work is addressed to a named active person | the assignee is chosen per order (data, `assignee_user_id`, orders.ex `@allowed`) | the pending work task is routed to the role label TENANT_ADMIN until assigned (generate_pack.exs, `maintenance_work`): a different default role per tenant is A) a role setting or B) a pack-definition option today the definition is core; OWNER |
| BP-MAINTENANCE-06 report the work done | the executor reports what was done (1 to 2000 characters) | nothing found | text only; no failure code, parts or hours: C) core change in a later CMMS slice (D-224/D-225), OWNER |
| BP-MAINTENANCE-07 close | a separate person closes after the work is reported | who closes: the close task is routed to the role label TENANT_ADMIN in the pack definition (generate_pack.exs, `maintenance_close`) | a tenant cannot add an approval step or change the closer without editing the definition: A) definition customization by the tenant designer is the preferred route if the platform allows editing a pack definition: UNVERIFIED, OWNER |
| BP-MAINTENANCE-08 read and list orders | orders are listed by status and asset | filters are the caller's choice | none |
| BP-MAINTENANCE-09/10/11 screens (partial) | forms for request, order and My work orders | nothing found; texts are the product's catalog | none until built; a tenant label change is a catalog matter, UNVERIFIED |
| BP-MAINTENANCE-12/13 export and owner-list import | platform functions, not CMMS practice | credentials are configured by hash (deployment configuration) | not tenant customization: platform scope |
| BP-MAINTENANCE-14..23 security | tenant isolation, separation of duties, uniform 404, idempotent create | none by design | these are product invariants (INV-1, INV-2, INV-5), not customization points |

Module-level switch: the module is behind the release flag `config :letflow, :maintenance_enabled` (default
false, `config/config.exs`; true in `config/test.exs`; read only in
`lib/letflow/modules/maintenance/flag.ex`). That is a deployment flag of the platform, not a tenant setting.

## Assumptions

- UAT assumption, to be confirmed by the process owner: a tenant-defined urgency list and a tenant-chosen
  closer role are wanted; no source in the repository says so.
- A tenant's ability to edit the maintenance pack definitions was not traced in this task; marked UNVERIFIED.

# Defaults of a new stock document (mobile)
Org unit: the last chosen, else the first active. Place: the last chosen. Responsible (From side): the user's
linked employee, else the last chosen (per user, on the device). A field left empty says why under it.

## The employee link (diagnosis, 2026-12-01)
- It is `org_employee.user_id`, matched with `user_id` of `GET /api/v1/me/access`. Only a person sets it (web
  Employees screen, "User account", or import column `user_id`): no link at user creation or first sign-in.
- The responsible field takes only a live active `org_employee` (`Letflow.Modules.Stock.Handlers`), not a user.
Options for a flat company (not built; the PM decides):
1. Recommended, no code: one employee per administrator, with its user account picked (about a minute each).
2. Create and link the employee at user creation or first sign-in, plus backfill: ~200-300 lines, security review.
3. Let the field accept a user: handlers, balances, print forms and both clients change; large, not advised.

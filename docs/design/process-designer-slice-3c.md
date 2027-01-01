# Process designer slice 3C: what the recorded node entries allow beyond the replay (REQ-802)

Read on the product's `origin/main` at `bc245ed3e6949c3640548362b68aef4e99a2f8c2`; every fact below was read at that commit.

## Status

This file is a proposal. It builds nothing, grants nothing and decides nothing: no code, no route, no permission, no rule and no screen comes out of it. What "slice 3C" is is the owner's or the portfolio manager's to pick, and the same answer may close the designer line instead of opening a slice (`docs/uat/ba-decisions/T-1651.md`, item 8). No candidate below is started before it has a requirement of its own: this note is what such a requirement is written from.

The ranking in "Ranking against the pilot" is a UAT assumption, to be confirmed by the process owner. It was not measured with users: the pilot plan is a document, and no pilot company has been named (`docs/runbooks/pilot-first-month.md`, section "Status").

## What the recorded entries hold

Since REQ-793 the engine writes one `NODE_ENTERED` event for every node a token enters (`lib/letflow/engine/node_entries.ex::entries`). The event holds three fields and nothing else: `node_id`, `node_type` and `via_edge_id`. The entry is written in the same transaction as the move that caused it, right after that move's triggering event, so the entry and the move commit or roll back together (`lib/letflow/engine/node_entries.ex`, moduledoc; `docs/design/process-designer.md`, section "Instance path").

Only moves committed after the REQ-793 deploy have entries. An instance that moved earlier has none, and none are backfilled for it: the event "changes no state: no outbox, webhook, backfill or replay effect" (`lib/letflow/engine/node_entries.ex`). For such an instance the gateways, sub-processes and END are still inferred (`docs/design/process-designer.md`, section "Instance path").

One known limitation comes with the third field: two edges with the same source and the same target are not told apart. `via_edge_id` is the first of them in declaration order, even when the second one was the edge taken; an exact id would need a change to the transition kernel (`lib/letflow/engine/node_entries.ex`, section "Known limitation").

The entries are read today per instance and through the instance's own routes only: `GET /instances/:id/history`, filtered by the event type `NODE_ENTERED`, under the `:InstancesRead` permission (`lib/letflow/routers/instances.ex::handle_history`). The instance's timeline route carries the same entries next to a step log derived from them, one row per node visit with the time the visit started, the time it ended and how long it took (`lib/letflow/routers/instances.ex::handle_timeline`, `lib/letflow/instances/step_log.ex::steps`). No route reads the entries across instances.

The list route `GET /instances` renders exactly the keys of `list_item_map/1` and nothing else, as found on `origin/main` at implement time:

    instance_id, definition_id, correlation_key, scope_node_id, status, started_at

(`lib/letflow/routers/instances.ex::list_item_map`). It renders no current node, no step and no event.

## Candidates

What the recorded entries allow beyond the replay of one instance is a list of candidates. The table names what a user would see, what data it needs, whether a read that does not exist today is needed, the size of the change and who could see it. Size is S (web only, on routes that exist), M (one new read route or one new response field, plus a web change) or L (anything more: several routes, a stored summary, a migration or a new permission).

| Candidate | What the user sees | Data it needs | New read needed | Size | Who could see it |
|---|---|---|---|---|---|
| Time spent per step across the instances of one definition version | On the definition version's page, the time each step of that version took over the instances that ran it. | The step log of every instance of that version: per node visit, when it started, when it ended and how long it took (`lib/letflow/instances/step_log.ex::steps`). | A new read route that aggregates the step log over the instances of one definition version. No route of `lib/letflow/routers/instances.ex` answers it: `GET /instances` renders no step, and `GET /instances/:id/history` and `GET /instances/:id/timeline` are per instance. | M | PLATFORM_ADMIN, PROCESS_DESIGNER, PROCESS_OPERATOR, TASK_WORKER, TENANT_ADMIN and TENANT_AUDITOR: the roles of `docs/roles.md` that hold `:InstancesRead`. Not STOREKEEPER: the `:STOREKEEPER` clause of `lib/letflow/api/authorization.ex::core_role_allows?` names no `:InstancesRead`, and the `role_grants` of `lib/letflow/modules/stock/stock.ex` name none either. |
| A marker on the diagram of how many running instances stand at each node, and since when | On the definition version's diagram, a badge per node: how many running instances stand at that node, and since when the oldest of them has stood there. | The running instances of one definition version, the node each of them stands at, and the time that node visit began (`lib/letflow/instances/step_log.ex::steps` gives the open visit: it has no end). | A new read route that counts, for one definition version, the running instances per node and the time the oldest standing visit began. No route of `lib/letflow/routers/instances.ex` answers it: `GET /instances` renders no current node, and the two instance routes are per instance. | M | PLATFORM_ADMIN, PROCESS_DESIGNER, PROCESS_OPERATOR, TASK_WORKER, TENANT_ADMIN and TENANT_AUDITOR: the roles of `docs/roles.md` that hold `:InstancesRead`. Not STOREKEEPER: the `:STOREKEEPER` clause of `lib/letflow/api/authorization.ex::core_role_allows?` names no `:InstancesRead`, and the `role_grants` of `lib/letflow/modules/stock/stock.ex` name none either. |
| How often each connection was taken across instances | On the definition version's diagram, a count per connection: how often the instances that ran that version took it. | The `via_edge_id` of every recorded entry of the instances of one definition version. | A new read route that counts the recorded entries by `via_edge_id` over the instances of one definition version. No route of `lib/letflow/routers/instances.ex` answers it: the history route is per instance and the list route renders no event. The count inherits the known limitation: two edges with the same source and target are not told apart. | M | PLATFORM_ADMIN, PROCESS_DESIGNER, PROCESS_OPERATOR, TASK_WORKER, TENANT_ADMIN and TENANT_AUDITOR: the roles of `docs/roles.md` that hold `:InstancesRead`. Not STOREKEEPER: the `:STOREKEEPER` clause of `lib/letflow/api/authorization.ex::core_role_allows?` names no `:InstancesRead`, and the `role_grants` of `lib/letflow/modules/stock/stock.ex` name none either. |
| Waiting since on the page of one running instance | On the page of one running instance, the steps that are still waiting and since when each of them waits. | The recorded entries of that one instance and the state of each node after them: the instance's own timeline already carries the events and the derived step log (`lib/letflow/routers/instances.ex::handle_timeline`), and the replay reads the same entries through the history route (`web/src/hooks/useInstances.ts::useInstanceNodeEntries`, `web/src/api/instances.ts`). | None: both routes exist, and the page already reads the instance's timeline (`docs/design/process-designer.md`, section "Instance path"). | S | PLATFORM_ADMIN, PROCESS_DESIGNER, PROCESS_OPERATOR, TASK_WORKER, TENANT_ADMIN and TENANT_AUDITOR: the roles of `docs/roles.md` that hold `:InstancesRead`. Not STOREKEEPER: the `:STOREKEEPER` clause of `lib/letflow/api/authorization.ex::core_role_allows?` names no `:InstancesRead`, and the `role_grants` of `lib/letflow/modules/stock/stock.ex` name none either. |

## Ranking against the pilot

The rule: a candidate with a named step of the pilot plan comes first, then the candidates by size (S, M, L), then in the order of the table. No candidate has a named step: `docs/runbooks/pilot-first-month.md` names no process, no instance and no designer screen in any week, so every candidate below answers "no step of the pilot plan" and the order is the size order.

Stock documents post through process instances, and an opening document waits for an approve task by a second person (`lib/letflow/modules/stock/documents/posting.ex`): an opening document starts one `stock_opening` instance instead of a receipt one, its `submit` task is completed right after the start by the issuing user, and completing its `approve` task, which is a second person (`distinct_from ["submit"]`), runs the posting handler. Asset documents post the same way, through one `assets_commission` instance (`lib/letflow/modules/assets/documents/posting.ex`). The nearest pilot use of every candidate is therefore the same question: where a document of the company waits, and since when.

1. **Waiting since on the page of one running instance** (S). No step of the pilot plan names it; the nearest pilot use is the company's own stock, where an opening document waits for the approve task of a second person, and the administrator opens that running instance to see which recorded step waits and since when.
2. **Time spent per step across the instances of one definition version** (M). No step of the pilot plan names it; the nearest pilot use is the same company's documents, whose steps are the ones a duration per step would be read for.
3. **A marker on the diagram of how many running instances stand at each node, and since when** (M). No step of the pilot plan names it; the nearest pilot use is the same company's running documents, seen from the definition they run through: where each of them stands, and since when.
4. **How often each connection was taken across instances** (M). No step of the pilot plan names it; the nearest pilot use is the same company's documents again, seen from the connections of the definition they run through.

## Not proposed

- A backfill of entries for the instances that moved before the REQ-793 deploy.
- Delivering `NODE_ENTERED` to webhooks or to the outbox: the event "changes no state: no outbox, webhook, backfill or replay effect" (`lib/letflow/engine/node_entries.ex`).
- Auto-play and variables at a step (REQ-799, criterion RQ10: "Out of scope: auto-play, variables at a step, backfill, backend change"; `docs/requirements.yaml`).
- Giving `:InstancesRead` or any other permission to STOREKEEPER.
- Any change to the transition kernel, the module `Letflow.Engine.Transition` (`lib/letflow/engine/transition.ex`): the kernel is untouched by the entries, and the known limitation of two edges with the same source and target stays as it is (`lib/letflow/engine/node_entries.ex`, section "Known limitation").

## Sources

Every path below exists at the commit this note was read at.

| Path | What it is read for |
|---|---|
| `docs/design/process-designer.md` | the design of the instance path; its section "Instance path" |
| `docs/requirements.yaml` | REQ-802 and REQ-799, criterion RQ10 |
| `docs/roles.md` | the roles that hold `:InstancesRead` |
| `docs/runbooks/pilot-first-month.md` | the pilot plan: its weeks and its status |
| `docs/uat/ba-decisions/T-1651.md` | item 8, the open designer line |
| `lib/letflow/api/authorization.ex` | the `:STOREKEEPER` clause of `core_role_allows?` |
| `lib/letflow/engine/node_entries.ex` | the writer of the entry and its moduledoc |
| `lib/letflow/engine/transition.ex` | the kernel the entries leave untouched |
| `lib/letflow/instances/step_log.ex` | the step log derived from the entries |
| `lib/letflow/modules/assets/documents/posting.ex` | how an asset document posts |
| `lib/letflow/modules/stock/documents/posting.ex` | how a stock document posts |
| `lib/letflow/modules/stock/stock.ex` | the stock `role_grants` of STOREKEEPER |
| `lib/letflow/routers/instances.ex` | the instance routes and the keys of the list route |
| `web/src/api/instances.ts` | the call that asks the history route for the entries |
| `web/src/hooks/useInstances.ts` | the replay's read of the entries |

defmodule Letflow.Modules.MesCore do
  @moduledoc """
  Module `mes_core` (T-1841, MES phase 1 task M1; plan `docs/design/mes/13-phase1-plan.md` sections 3, 9
  and 11; decision draft 0087): the foundation of the manufacturing execution module (M1 shell, 0.1.0).

  It declares the id, the version, the dependencies (`catalog_items`, `locations`, `org`, `stock`: the
  item, lot, location, org and stock masters that M2..M4 build on) and an empty pack. It has no
  permissions, no role grants, no routes, no handlers, no ledger and no `on_install`. No tenant gets it
  installed by this change; installing it is a tenant admin's own act, as for every module.

  M2 (T-3795, version 0.2.0) adds the recipe types `mes_recipe`, `mes_recipe_version` and `mes_recipe_line`
  and their writers, `Letflow.Modules.MesCore.Recipes` (no route, no permission yet: the first caller
  that exposes them brings its own). Types are managed: the generic entity routes answer 403.

  M3 (version 0.3.0) adds `mes_work_order` and `mes_batch_record` and their writers,
  `Letflow.Modules.MesCore.WorkOrders` (number scheme, status flow; no route, no permission yet).

  M9 (version 0.4.0) adds `mes_deviation` and `mes_signature` (signer, time, meaning text) and their writers,
  `Letflow.Modules.MesCore.Deviations` (no route, no permission yet).

  M6 (version 0.5.0) adds `mes_qc_sample` and `mes_qc_result` (limits per line) and their writers,
  `Letflow.Modules.MesCore.Qc` (draw, record result, release / hold / reject; no route, no permission yet).

  M2 routes (REQ-926, version 0.6.0): `Letflow.Modules.MesCore.Router` exposes the recipe writers under
  `/api/v1/modules/mes_core/recipes` with the permissions `MesRecipeRead` and `MesRecipeManage`
  (no `role_grants`: only TENANT_ADMIN and PLATFORM_ADMIN hold them; the roles are plan task M10).

  M3 routes (REQ-927, version 0.7.0): the same router exposes the work order and batch record writers
  (`Letflow.Modules.MesCore.WorkOrders`) under `/work-orders` with `MesWorkOrderRead` and `MesWorkOrderManage`
  (no `role_grants`; roles are plan task M10).

  M4a (REQ-928, version 0.8.0, decision 0087 D1a): a ledger registration `mes_batch` (ledger id
  `mes_core:batch`, a batch EVENT register that counts events and holds no stock quantity), its
  posting handler `post_batch_event` (`Letflow.Modules.MesCore.Handlers`) and the permission
  `MesBatchPost`, so that a `mes_core` definition may call the `stock` batch handlers (decision 0082).
  M4b (REQ-929, version 0.9.0): the routes `consume`, `produce` and `batch-movements` of a work order
  (`Letflow.Modules.MesCore.BatchMovements`) and the pack process `mes_batch_movement`, the posting's
  only caller. `reverse`
  of the registration names `MesWorkOrderManage` (a posting of this register is never reversed: the
  policy accepts no `reversal`), `read` and `reconcile` name `MesWorkOrderRead`.

  M5 (REQ-930, no version bump): installing the module switches the stock setting `lot_hold_enabled`
  on once (`Letflow.Modules.MesCore.LotHold`), with one audit entry.

  M6 (REQ-931, version 0.11.0): the routes that draw a QC sample, record a result line and read the
  samples of a batch, with the permissions `MesQcRead` and `MesQcManage` (no `role_grants`). The decision
  route (`POST /samples/:sample_id/decide`, `MesQcManage` and `CatalogLotQuality`) writes the sample and the lot status.

  M7 (REQ-932, version 0.12.0): two trace routes over the stock ledger, `GET /trace/backward/:lot_id` and
  `GET /trace/forward/:lot_id` (`Letflow.Modules.MesCore.Trace`), with the permission `MesTraceRead` (no
  `role_grants`; the read also needs `StockRead`). No screen, no write, no migration.

  M8b2 (REQ-934 part 2, version 0.14.0): `GET /batches/:batch_id/report/print`, the print of the report, same permission.
  M8 part 1 (REQ-933, version 0.13.0): one read route, `GET /batches/:batch_id/report`, over
  `Letflow.Modules.MesCore.BatchReport.read/2`, with the permission `MesBatchReportRead` (no `role_grants`).
  No screen, no write, no migration.

  M9 part 2 (REQ-935, version 0.16.0): the routes `POST /work-orders/:id/deviations` (raise a deviation),
  `GET /deviations/:id` and `GET /work-orders/:id/deviations`, with the permissions `MesDeviationManage` and
  `MesDeviationRead` (no `role_grants`; roles are plan task M10). M9 part 3 (REQ-935, version 0.17.0): `POST /deviations/:id/signatures` and
  `POST /deviations/:id/close`, both `MesDeviationManage` (no new permission).

  Every later MES task (M2..M11) extends this module and bumps `:version` (pack content is not part of
  the manifest hash, plan section 10).
  """

  @behaviour Letflow.Modules.Module

  import Letflow.Modules.Module, only: [defmanifest: 1]

  alias Letflow.Modules.EntityActivation
  alias Letflow.Modules.MesCore.LotHold

  # Must stay equal to `manages_entity_types` in the manifest (defmanifest takes literals).
  @types [
    "mes_recipe",
    "mes_recipe_version",
    "mes_recipe_line",
    "mes_work_order",
    "mes_batch_record",
    "mes_deviation",
    "mes_signature",
    "mes_qc_sample",
    "mes_qc_result"
  ]

  @impl true
  defmanifest(
    id: "mes_core",
    version: "0.17.0",
    # 0.17.0 (REQ-935 part 3, MES M9c) adds the sign and close routes of a deviation, both MesDeviationManage (class A: no type change).
    # 0.16.0 (REQ-935 part 2, MES M9b) adds MesDeviationRead, MesDeviationManage and the raise and read routes of a deviation (class A: no type change).
    # 0.13.0 (REQ-933, MES M8) adds MesBatchReportRead and the batch report route (class A: no type change).
    # 0.14.0 (REQ-934, MES M8b2) adds the print route of the batch report (same permission; class A: no type change).
    # 0.15.0 (REQ-935 part 1, MES M9a) closes the signature meaning to four keys (prepared, verified, approved, released); class A: no type change.
    # 0.12.0 (REQ-932, MES M7) adds MesTraceRead and the two lot trace routes (class A: no type change).
    # 0.11.0 (REQ-931 part 2, MES M6) adds the decide route (MesQcManage and CatalogLotQuality; class A: no type change).
    # 0.10.0 (REQ-931 part 1, MES M6) adds MesQcRead, MesQcManage and the QC sample and result routes (class A: no type change).
    # 0.9.0 (REQ-929, MES M4b) adds the consume, produce and movement routes and the movement process (step-less: no type change).
    # 0.8.0 (REQ-928, MES M4a) adds the batch event ledger registration, its posting handler and MesBatchPost (step-less: no type change).
    # 0.7.0 (REQ-927, MES M3) adds the permissions MesWorkOrderRead and MesWorkOrderManage and the work order and batch record routes (class A: no type change).
    # 0.6.0 (REQ-926, MES M2) adds the permissions MesRecipeRead and MesRecipeManage and the recipe routes (class A: no type change).
    # 0.5.0 added the QC sample and result types, 0.4.0 added the deviation and signature types, 0.2.0 added the three recipe entity types, 0.3.0 the work order and batch record (class A: new types only).
    min_upgradable_from: "0.1.0",
    depends_on: ["catalog_items", "locations", "org", "stock"],
    pack: "modules/mes_core/pack.json",
    permissions: [
      :MesRecipeRead,
      :MesRecipeManage,
      :MesWorkOrderRead,
      :MesWorkOrderManage,
      :MesBatchPost,
      :MesQcRead,
      :MesQcManage,
      :MesTraceRead,
      :MesBatchReportRead,
      :MesDeviationRead,
      :MesDeviationManage
    ],
    role_grants: %{},
    required_roles: [],
    settings_schema: nil,
    route_policies: [
      {"POST", "/recipes", :MesRecipeManage},
      {"GET", "/recipes", :MesRecipeRead},
      {"GET", "/recipes/:id", :MesRecipeRead},
      {"POST", "/recipes/:id/versions", :MesRecipeManage},
      {"GET", "/recipes/:id/versions/:version_id", :MesRecipeRead},
      {"POST", "/recipes/:id/versions/:version_id/lines", :MesRecipeManage},
      {"POST", "/recipes/:id/versions/:version_id/approve", :MesRecipeManage},
      {"POST", "/work-orders", :MesWorkOrderManage},
      {"GET", "/work-orders", :MesWorkOrderRead},
      {"GET", "/work-orders/:id", :MesWorkOrderRead},
      {"POST", "/work-orders/:id/transition", :MesWorkOrderManage},
      {"POST", "/work-orders/:id/batches", :MesWorkOrderManage},
      {"POST", "/work-orders/:id/consume", :MesBatchPost},
      {"POST", "/work-orders/:id/produce", :MesBatchPost},
      {"GET", "/work-orders/:id/batch-movements", :MesWorkOrderRead},
      {"POST", "/batches/:batch_id/samples", :MesQcManage},
      {"GET", "/batches/:batch_id/samples", :MesQcRead},
      {"POST", "/samples/:sample_id/results", :MesQcManage},
      {"POST", "/samples/:sample_id/decide", :MesQcManage},
      {"GET", "/samples/:sample_id", :MesQcRead},
      {"GET", "/trace/backward/:lot_id", :MesTraceRead},
      {"GET", "/trace/forward/:lot_id", :MesTraceRead},
      {"GET", "/batches/:batch_id/report", :MesBatchReportRead},
      {"GET", "/batches/:batch_id/report/print", :MesBatchReportRead},
      {"POST", "/work-orders/:id/deviations", :MesDeviationManage},
      {"POST", "/deviations/:id/signatures", :MesDeviationManage},
      {"POST", "/deviations/:id/close", :MesDeviationManage},
      {"GET", "/deviations/:id", :MesDeviationRead},
      {"GET", "/work-orders/:id/deviations", :MesDeviationRead}
    ],
    manages_entity_types: [
      "mes_recipe",
      "mes_recipe_version",
      "mes_recipe_line",
      "mes_work_order",
      "mes_batch_record",
      "mes_deviation",
      "mes_signature",
      "mes_qc_sample",
      "mes_qc_result"
    ],
    scope_declarations: %{
      "mes_recipe" => :tenant_wide,
      "mes_recipe_version" => :tenant_wide,
      "mes_recipe_line" => :tenant_wide,
      "mes_work_order" => :tenant_wide,
      "mes_batch_record" => :tenant_wide,
      "mes_deviation" => :tenant_wide,
      "mes_signature" => :tenant_wide,
      "mes_qc_sample" => :tenant_wide,
      "mes_qc_result" => :tenant_wide
    },
    write_handlers: [
      %Letflow.Modules.WriteHandlerSpec{
        name: "post_batch_event",
        function: {Letflow.Modules.MesCore.Handlers, :post_batch_event},
        targets: ["mes_batch_record"],
        args: %{
          "batch_record_id" => %{required: true},
          "event" => %{required: true},
          "document_type" => %{required: true},
          "document_id" => %{required: true}
        },
        posts_ledger: "mes_batch",
        reads: ["mes_batch_record"]
      }
    ],
    ledger: %{
      "mes_batch" => %{
        ledger_ids: {:fixed, ["mes_core:batch"]},
        slots: [
          %{name: "batch", format: :uuid, required: true},
          %{name: "event", format: :token, required: true}
        ],
        causes: %{
          "consumed" => %{sign_rule: :positive, reason_required: false},
          "produced" => %{sign_rule: :positive, reason_required: false}
        },
        units: ["event"],
        permissions: %{
          post: :MesBatchPost,
          reverse: :MesWorkOrderManage,
          read: :MesWorkOrderRead,
          reconcile: :MesWorkOrderRead
        },
        policy: {Letflow.Modules.MesCore.LedgerPolicy, :declare}
      }
    }
  )

  @impl true
  def router, do: Letflow.Modules.MesCore.Router

  @impl true
  def on_install(prefix, _settings, ctx) do
    with :ok <- EntityActivation.activate_and_promote(prefix, ctx, @types),
         do: LotHold.switch_on(prefix, ctx.actor_id)
  end

  defdelegate create_recipe(prefix, attrs, opts), to: Letflow.Modules.MesCore.Recipes
  defdelegate create_version(prefix, recipe_id, opts), to: Letflow.Modules.MesCore.Recipes
  defdelegate add_line(prefix, version_id, attrs, opts), to: Letflow.Modules.MesCore.Recipes
  defdelegate approve_version(prefix, version_id, opts), to: Letflow.Modules.MesCore.Recipes

  defdelegate create_work_order(prefix, attrs, opts), to: Letflow.Modules.MesCore.WorkOrders
  defdelegate transition(prefix, order_id, to, opts), to: Letflow.Modules.MesCore.WorkOrders
  defdelegate record_batch(prefix, order_id, attrs, opts), to: Letflow.Modules.MesCore.WorkOrders

  defdelegate raise_deviation(prefix, order_id, attrs, opts),
    to: Letflow.Modules.MesCore.Deviations

  defdelegate sign(prefix, deviation_id, attrs, opts), to: Letflow.Modules.MesCore.Deviations
  defdelegate close_deviation(prefix, deviation_id, opts), to: Letflow.Modules.MesCore.Deviations

  defdelegate draw_sample(prefix, batch_id, attrs, opts), to: Letflow.Modules.MesCore.Qc
  defdelegate add_result(prefix, sample_id, attrs, opts), to: Letflow.Modules.MesCore.Qc
  defdelegate decide(prefix, sample_id, decision, attrs, opts), to: Letflow.Modules.MesCore.Qc
end

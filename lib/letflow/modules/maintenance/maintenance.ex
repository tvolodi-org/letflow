defmodule Letflow.Modules.Maintenance do
  @moduledoc """
  Module `maintenance` (REQ-893, CMMS slice 1 part 1; `docs/cmms/scope-draft.md`): the skeleton of the
  maintenance management module. It declares the two record types (`maintenance_work_request`,
  `maintenance_work_order`, each linked to one asset card by a declarative `asset_card_id`, decision
  0076) and the two document types `maintenance_request` (prefix `WR`) and `maintenance_order`
  (prefix `WO`; year scope, pad 6, as the asset document types). REQ-894 (part 2, version 0.2.0) adds
  the work request routes (`Letflow.Modules.Maintenance.Router`) and the three tenant-scope atoms
  `MaintenanceRequestCreate`, `MaintenanceRead` and `MaintenanceOrderManage`. REQ-895 (part 3, version
  0.3.0) adds the four photo routes of a request (`Letflow.Modules.Maintenance.Photos`, owner kind
  `maintenance_work_request` of `Letflow.Attachments.Owners`), no new atom. REQ-896 (part 4, version 0.4.0) adds the four work order routes
  (`Letflow.Modules.Maintenance.Orders`) and the pack process `maintenance_work_order`, no new atom.
  REQ-897 (part 5, version 0.5.0) adds the two write handlers
  (`Letflow.Modules.Maintenance.Handlers`) that store what was done on the work order and who
  closed it; the pack process `maintenance_work_order` calls them from its two human tasks, still
  no new atom. Version 0.6.0 (D-204, T-3023) makes the process definition-driven: pack process 2.0.0
  calls the two handlers as `module_call` steps after the two tasks (both are module family entries
  under `MaintenanceOrderManage`); the 1.1.0 `module_writes` shape still serves its open instances.
  Version 0.7.0 (M-6, REQ-914, BP-MAINTENANCE-24/25, owner D-269) adds the equipment class with its
  work types and periods (`maintenance_class`), the card-to-class link with per-card exceptions
  (`maintenance_card_class`), the order fields `type`, `plan_id` and `planned_date`, the setting
  `combine_mode` (`absorb` | `add_up`) and the atom `MaintenancePlanManage`; the code is in
  `Classes`, `Combine` and `Settings`. All of it is additive, so the upgrade window is unchanged.
  Version 0.8.0 (M-7 B, REQ-916, BP-MAINTENANCE-26) adds the plan engine (`Plans`): the type
  `maintenance_plan_due` (one row per work per due date turned into an order), the class fields
  `plan_status` and `plan_resumed_on`, the settings `plan_horizon_days`, `plan_cap_per_class` and
  `plan_cap_per_run`, and two routes (`PUT /classes/:id/plan`, `POST /plans/run`), no new atom.
  Version 0.9.0 (M-8, REQ-923, BP-MAINTENANCE-28) adds the meters of an item and their hand-entered
  readings (`Meters`; types `maintenance_meter`, `maintenance_meter_reading`), four routes and the
  narrow atom `MaintenanceMeterReadingEnter`, granted to no role.
  Version 0.10.0 (M-9, REQ-924, BP-MAINTENANCE-29) adds the planner's move of a due date
  (`POST /cards/:card_id/plan/move`, `Plans.move_due/4`) and the link field `work_anchors`, no new atom.
  The manifest has no
  `role_grants`, so the only holders are the two administrator catch-alls (decision 0055 D7).

  ## Release flag

  `config :letflow, :maintenance_enabled` is `false` in `config/config.exs` and turned on only by
  `config/test.exs` (no environment variable, no `runtime.exs` line);
  `Letflow.Modules.Maintenance.Flag.enabled?/0` is its only reader and `enabled?/0` here
  delegates to it.
  While it is false `Letflow.Modules.Installs.install/3` of `"maintenance"` answers
  `{:error, :unknown_module}` before anything is written, so the install route answers the 404 of an
  unknown module id. Turning it on installs nothing anywhere: a tenant administrator installs the
  module per tenant on request, as every module.

  ## Upgrade window

  The manifest declares `min_upgradable_from: "0.1.0"`: the record shape of both types has been the
  one of the module's first version, so every version from 0.1.0 to this one upgrades without a
  step. Without the window a version bump would strand every tenant that holds an older one
  (T-1860, `test/letflow/modules/upgrade_window_test.exs` G1).

  ## Not here

  Screens, any role grant, a seed or a QA
  tenant. The 2000-character limit of `description` and the `urgency` value rules of the writers are
  checked by the writer (REQ-894): the entity type system has no string length bound.
  """

  @behaviour Letflow.Modules.Module

  import Letflow.Modules.Module, only: [defmanifest: 1]

  alias Letflow.Documents
  alias Letflow.Modules.EntityActivation

  # Must stay equal to `manages_entity_types` in the manifest below (defmanifest takes literals).
  # The request is first: the order's foreign key needs its table.
  @types [
    "maintenance_work_request",
    "maintenance_work_order",
    "maintenance_class",
    "maintenance_card_class",
    "maintenance_plan_due",
    "maintenance_meter",
    "maintenance_meter_reading"
  ]

  @document_types [
    %{
      key: "maintenance_request",
      owner_module: "maintenance",
      numbering_scope: :year,
      number_prefix: "WR",
      number_pad: 6,
      legal_entity_required: false,
      declared_fields: %{}
    },
    %{
      key: "maintenance_order",
      owner_module: "maintenance",
      numbering_scope: :year,
      number_prefix: "WO",
      number_pad: 6,
      legal_entity_required: false,
      declared_fields: %{}
    }
  ]

  @doc "The document types this module registers at install."
  @spec document_types() :: [map()]
  def document_types, do: @document_types

  @doc "True when the release flag `:maintenance_enabled` is on (default and production: off)."
  @spec enabled?() :: boolean()
  defdelegate enabled?(), to: Letflow.Modules.Maintenance.Flag

  @impl true
  defmanifest(
    id: "maintenance",
    version: "0.10.0",
    # T-2400: step-less window from 0.1.0 (the entity types and the pack process of 0.2.0..0.5.0 are
    # additive); the plan's class rows still gate unsafe changes. Without it a bump strands every tenant.
    min_upgradable_from: "0.1.0",
    depends_on: ["assets"],
    pack: "modules/maintenance/pack.json",
    permissions: [
      :MaintenanceRequestCreate,
      :MaintenanceRead,
      :MaintenanceOrderManage,
      :MaintenancePlanManage,
      :MaintenanceMeterReadingEnter
    ],
    role_grants: %{},
    required_roles: [],
    settings_schema: %{
      "type" => "object",
      "properties" => %{
        "combine_mode" => %{"type" => "string", "enum" => ["absorb", "add_up"]},
        "plan_horizon_days" => %{"type" => "integer", "minimum" => 1, "maximum" => 365},
        "plan_cap_per_class" => %{"type" => "integer", "minimum" => 1, "maximum" => 1000},
        "plan_cap_per_run" => %{"type" => "integer", "minimum" => 1, "maximum" => 5000}
      },
      "additionalProperties" => false
    },
    route_policies: [
      {"POST", "/requests", :MaintenanceRequestCreate},
      {"GET", "/requests", :MaintenanceRead},
      {"GET", "/requests/:id", :MaintenanceRead},
      {"POST", "/requests/:id/reject", :MaintenanceOrderManage},
      {"POST", "/requests/:id/photos", :MaintenanceRequestCreate},
      {"GET", "/requests/:id/photos", :MaintenanceRead},
      {"GET", "/requests/:id/photos/:photo_id/original", :MaintenanceRead},
      {"GET", "/requests/:id/photos/:photo_id/thumbnail", :MaintenanceRead},
      {"POST", "/orders", :MaintenanceOrderManage},
      {"GET", "/orders", :MaintenanceRead},
      {"GET", "/orders/:id", :MaintenanceRead},
      {"POST", "/orders/:id/assign", :MaintenanceOrderManage},
      {"POST", "/classes", :MaintenancePlanManage},
      {"GET", "/classes", :MaintenanceRead},
      {"GET", "/classes/:id", :MaintenanceRead},
      {"PUT", "/classes/:id", :MaintenancePlanManage},
      {"PUT", "/cards/:card_id/class", :MaintenancePlanManage},
      {"GET", "/cards/:card_id/plan", :MaintenanceRead},
      {"GET", "/settings", :MaintenanceRead},
      {"PUT", "/settings", :MaintenancePlanManage},
      {"PUT", "/classes/:id/plan", :MaintenancePlanManage},
      {"POST", "/plans/run", :MaintenancePlanManage},
      {"GET", "/plans/due", :MaintenanceRead},
      {"POST", "/cards/:card_id/plan/move", :MaintenancePlanManage},
      {"POST", "/meters", :MaintenancePlanManage},
      {"GET", "/cards/:card_id/meters", :MaintenanceRead},
      {"POST", "/meters/:id/readings", :MaintenanceMeterReadingEnter},
      {"GET", "/meters/:id/readings", :MaintenanceRead}
    ],
    manages_entity_types: [
      "maintenance_work_request",
      "maintenance_work_order",
      "maintenance_class",
      "maintenance_card_class",
      "maintenance_plan_due",
      "maintenance_meter",
      "maintenance_meter_reading"
    ],
    scope_declarations: %{
      "maintenance_work_request" => {:column, "org_unit_id"},
      "maintenance_work_order" => {:column, "org_unit_id"},
      "maintenance_class" => :tenant_wide,
      "maintenance_card_class" => :tenant_wide,
      "maintenance_plan_due" => :tenant_wide,
      "maintenance_meter" => :tenant_wide,
      "maintenance_meter_reading" => :tenant_wide
    },
    write_handlers: [
      %Letflow.Modules.WriteHandlerSpec{
        name: "record_done",
        # D-204 (T-3023): a catalogue entry of the module family (a `module_call` step of the pack
        # process version 2.0.0). It also still serves the `module_writes` line of an open 1.1.0 task.
        permission: :MaintenanceOrderManage,
        side_effect_classes: [:write_module_record],
        idempotency_inputs: ["order_id"],
        function: {Letflow.Modules.Maintenance.Handlers, :record_done},
        targets: ["maintenance_work_order"],
        updates: %{"maintenance_work_order" => ["work_done", "done_by", "done_at"]},
        reads: ["maintenance_work_order"],
        args: %{
          "order_id" => %{required: true},
          # The old shape (a `module_writes` line, version 1.1.0) passes the typed text itself; the
          # `module_call` shape names the task whose SAVED output is read (amendment A of 0094).
          "work_done" => %{required: false},
          "task_node" => %{required: false}
        }
      },
      %Letflow.Modules.WriteHandlerSpec{
        name: "record_closed",
        permission: :MaintenanceOrderManage,
        side_effect_classes: [:write_module_record],
        idempotency_inputs: ["order_id"],
        function: {Letflow.Modules.Maintenance.Handlers, :record_closed},
        targets: ["maintenance_work_order"],
        updates: %{"maintenance_work_order" => ["closed_by", "closed_at"]},
        reads: ["maintenance_work_order"],
        args: %{
          "order_id" => %{required: true}
        }
      }
    ],
    # T-4634: the module's side-menu items, answered by GET /api/v1/me/menu (docs/bp/platform-side-menu.md).
    menu: [
      %{
        key: "maintenance.maintenance",
        order: 10,
        label: %{"en" => "Maintenance", "ru" => "Обслуживание", "kk" => "Қызмет көрсету"}
      },
      %{
        key: "maintenance.requests",
        parent: "maintenance.maintenance",
        order: 10,
        route: "/admin/maintenance/requests",
        permission: :MaintenanceRead,
        label: %{
          "en" => "Maintenance requests",
          "ru" => "Заявки на обслуживание",
          "kk" => "Қызмет көрсету өтініштері"
        }
      },
      %{
        key: "maintenance.orders",
        parent: "maintenance.maintenance",
        order: 20,
        route: "/admin/maintenance/orders",
        permission: :MaintenanceRead,
        label: %{
          "en" => "Maintenance orders",
          "ru" => "Наряды на обслуживание",
          "kk" => "Қызмет көрсету тапсырмалары"
        }
      },
      %{
        key: "maintenance.calendar",
        parent: "maintenance.maintenance",
        order: 30,
        route: "/admin/maintenance/calendar",
        permission: :MaintenanceRead,
        label: %{
          "en" => "Maintenance calendar",
          "ru" => "Календарь обслуживания",
          "kk" => "Қызмет көрсету күнтізбесі"
        }
      },
      %{
        key: "maintenance.my_orders",
        parent: "maintenance.maintenance",
        order: 40,
        route: "/maintenance/my-orders",
        permission: :TasksRead,
        label: %{
          "en" => "My maintenance orders",
          "ru" => "Мои наряды на обслуживание",
          "kk" => "Менің қызмет көрсету тапсырмаларым"
        }
      }
    ]
  )

  @impl true
  def router, do: Letflow.Modules.Maintenance.Router

  @doc """
  The setting keys this module writes itself: `combine_mode` has its own audited setter
  (`Letflow.Modules.Maintenance.Settings.put_combine_mode/3`), so the generic module-settings
  route refuses that key and keeps its stored value (owner rule 15 Dec 2026: one way to do a
  thing; the setter is the only writer).
  """
  @impl true
  @spec owned_setting_keys() :: [String.t()]
  def owned_setting_keys, do: Letflow.Modules.Maintenance.Settings.owned_setting_keys()

  @impl true
  def on_install(prefix, _settings, ctx) do
    with :ok <- EntityActivation.activate_and_promote(prefix, ctx, @types) do
      register_document_types(prefix, ctx)
    end
  end

  defp register_document_types(prefix, ctx) do
    Enum.reduce_while(@document_types, :ok, fn attrs, :ok ->
      case Documents.register_type(prefix, attrs, ctx) do
        {:ok, _type} -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end
end

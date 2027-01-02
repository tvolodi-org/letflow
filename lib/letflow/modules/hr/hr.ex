defmodule Letflow.Modules.Hr do
  @moduledoc """
  Module `hr` (T-4404, HR slice H1 build task B1; design `docs/bp/hr/h1-module-shell.md` sections
  3.3, 4.1 and 7; owner decisions D-276 and D-277): the shell of the human resources module.

  Two entity types, `hr_employee_card` (the HR card of one org employee, `org_employee_id` a
  real unique foreign key onto `org_employee`) and `hr_company_signer` (one signer period of one
  legal entity), shipped by the pack `priv/modules/hr/pack.json` (generated from
  `priv/modules/hr/entity_definitions/` by `priv/modules/hr/generate_pack.exs`). The module
  depends on `org`. Both types are in `manages_entity_types`, so the generic write routes answer
  403 `entity_type_managed`.

  ## Restriction rows (design 3.3)

  `on_install/3` activates the two types and then writes one `entity_type_restrictions` row per
  HR type and **no** `user_entity_type_grants` row. A tenant administrator holds `EntitiesQuery`
  and would otherwise read HR data through the generic routes; with the restriction rows
  `Letflow.Entities.TypeAccess` hides the types from every generic read and from the record
  history, exactly as an unknown type. HR data is then read only through the HR routes that check
  `:HrAccess` (later build tasks B2 to B5). This is the normal permission model applied to a new
  type: no masking, encryption, reveal action, read log or field-level restriction (D-277,
  postponed by the owner). The insert is idempotent (`on_conflict: :nothing`).

  B1 ships no route and no new permission atom: `:HrAccess` already exists in core
  (T-4373).

  Since T-4645 (owner D-286) both permissions of the module, `:HrAccess` and `:HrOrdersSignRead`,
  are declared in `priv/modules/hr/access.json` as `restricted`; neither is named in core code or
  in the manifest's own `permissions` list. A new permission of the module is a line in that file.

  Since T-4646 the permission of every route of the module is a line in the `routes` of the same
  file; the manifest's `route_policies` is empty and core code names no route of the module. A new
  route is a line there, the route in the router and a row in
  `test/letflow/modules/hr/access_test.exs`.

  ## T-4555 (owner D-276 point 1, 14 Dec 2026), version 0.8.0

  The Chief HR Officer list of B2 (T-4405) is GONE: the HR module follows the NORMAL model, so
  `:HrAccess` is granted to a ROLE through the tenant overlay (`Letflow.Api.TenantGrants`,
  `Authorization.grantable/0`) and every user who holds that role gets the HR menu, the HR
  processes and the HR data. The module therefore declares no permission atom of its own for the
  list (`:HrOfficersManage` and the two officers routes are gone), and the legacy
  `tenant_modules.settings["hr_officers"]` key of a tenant installed before this change is dropped
  (it is never read, so it can widen nobody). The director's right of H7-2 follows the same rule:
  the second per-user list (`hr_order_signers`) is gone with it, and `:HrOrdersSignRead` (the one
  atom the module still declares) is granted to a role like every other permission.

  The module version moved to 0.8.0 because the permission atom left the platform; that release
  carried the narrowing in `widens_grants` (GH #2586 / decision 0055 D7). The declaration is gone
  since 0.9.0: it describes one version step, and at the next one it matches no narrowing.

  ## H2 order types (T-4424, build task B1)

  Version 0.2.0 adds the order type `hr_order` and the three series registers
  `hr_order_reg_ls|k|p` (restricted like the H1 types), and `on_install/3` binds one number
  definition to each register (`hr.order.ls|k|p`, prefix `HR`, padding 2; Л/С no period, К and П per
  year; suffixes from P-3). `Letflow.Modules.Hr.OrderKinds` is the kind registry. The counter edit
  is the P-3 route `PUT /number-sequences/:key/counter`, which `:HrAccess` already guards.

  ## H6-1 (T-4412), version 0.3.0

  Adds the time register `hr_time_record` and the month row `hr_timesheet_month` (restricted like
  the other HR types), the two module settings `timesheet.hours_per_day` and
  `timesheet.hours_rounding` (`Letflow.Modules.Hr.Settings`) and the month sheet read
  `Letflow.Modules.Hr.Timesheets.sheet/3`. No route yet (H6-2).

  ## H3 hiring documents (T-4433, build task B1), version 0.4.0

  Adds the document kinds `hr_hiring_application` and `hr_contract` and the register
  `hr_contract_register` (restricted like the other HR types). `on_install/3` binds the number
  definition `hr.contract` (prefix `HR`, padding 2, period `none`; padding is the tenant's setting,
  design A-5) to the register type: the number is allocated at approval, never on the draft. The
  step-2 save rules are `Letflow.Modules.Hr.ContractRules`.

  ## H3 hiring order (T-4435, build task B2), version 0.5.0

  Adds the register type `hr_assignment` (restricted like the other HR types), opened by the
  approval of a `hiring` order and deleted when it is cancelled (`Letflow.Modules.Hr.Hiring`).

  ## H3 hiring process (T-4436, build task B3), version 0.6.0

  The pack ships the process `hr_hiring` (`Letflow.Modules.Hr.HiringProcess`) and the card gets the
  probation fields: the end date (from the approved hiring order) and the "passed" mark.

  ## H4-1 dismissal documents (T-4451, re-queued as T-4618), version 0.10.0

  (0.10.0 because T-4458 took 0.9.0 on the trunk.) Adds the document type `hr_dismissal_document` (application and notice), the register
  `hr_notice_register` (restricted like the other HR types), the notice series `hr.notice` (prefix
  `HR`, padding 2, per year, D3) and the order kind `dismissal`
  (`Letflow.Modules.Hr.Dismissal`).

  ## H5-2 leave documents (T-4457), version 0.7.0

  Adds the type `hr_leave_application` and the order kind `leave` (`Letflow.Modules.Hr.Leave`).

  ## H5-3 leave balance register (T-4458), version 0.9.0

  Adds the type `hr_leave_movement`, the register of the leave balance
  (`Letflow.Modules.Hr.LeaveMovements`): one row per movement (taken, returned, compensation,
  correction), the correction route and the plain read of the stored balance. T-4593 adds the
  accrual computed on read to that read, with no version change (no type, route or stored row).

  The version is 0.9.0, not 0.8.0: T-4555 already took 0.8.0 on the trunk (the Chief HR Officer
  list is gone), and a version that is not above the one already deployed is a change no tenant
  would upgrade to. The module has no per-module upgrade hook (`on_upgrade/2` is not a callback
  of `Letflow.Modules.Module`), so the version is a stamp here: the register starts empty and the
  officer records the opening balance with a correction.

  The `widens_grants` declaration of 0.8.0 is removed in this version: it declared a narrowing
  that the trunk has already taken, and `mix letflow.permission_matrix` refuses a declaration of
  a module whose version moves when no narrowing row matches it.

  ## The paid annual leave of a contract (T-5358), version 0.19.0

  The labour contract register row gains the optional `annual_leave_days`, fixed when the contract
  is approved (or posted by the card form) from the company setting, so a later change of the
  setting does not change an approved contract; a row without it prints the current setting.
  Additive, no data step. `min_data_version` moves with it, because a write that carries the
  field is validated against the tenant's ACTIVE definition.

  ## The signer of a document (T-5366, design T-5361 part a), version 0.18.0

  The Company signer period gains the person (`employee_id`), the Kazakh position, the basis of the
  right to sign, the preambles and `main`; the labour contract, the order and the dismissal notice
  gain `signer_id` and `drafted_by`, and the approval stores `signer_snapshot` (on the contract
  register row for a contract). Additive, no data step: a period with no `main` value is a main
  one, and a document approved before holds no snapshot and prints by date.
  `min_data_version` moves with it, because a write is validated against the tenant's ACTIVE
  definition.

  ## The bank BIK of the employee (T-5364), version 0.17.0

  The card gains the optional `bank_bik` (the BIK of the employee's bank), read by the readers of
  the card only. `min_data_version` moves with it, because a write is validated against the tenant's
  ACTIVE definition. The module also names the template values its print builders supply
  (`print_names/1`).

  ## The material liability mark of a contract (T-5367), version 0.16.0

  The labour contract register row gains the optional `materially_liable`, copied from the position
  (module `org` 0.5.0) when the contract is posted, so a later change of the position does not
  rewrite a signed contract. Additive, no data step. `min_data_version` moves with it, because a
  write that carries the field is validated against the tenant's ACTIVE definition.

  ## Contract facts of the company and the employee (T-5357), version 0.15.0

  The card gains the optional `personal_email`, `bank_name` and `bank_account` (read by the same
  readers as the residence address: `:HrAccess`). Additive, no data step. `min_data_version` moves
  with it, because a write that carries a field is validated against the tenant's ACTIVE definition.
  The company's own requisites are the module `org`'s (version 0.4.0).

  ## REQ-960 slice 2 (T-5263), version 0.14.0

  The labour contract (`hr_contract`) and its register row (`hr_contract_register`) gain ONE optional
  string field, `conclusion_place` (the place where the contract is concluded, the city of the header
  of the printed contract). Class A, additive: no data step, no row is rewritten. `min_data_version`
  moves with it, because a write that carries the field is validated against the tenant's ACTIVE
  definition.

  ## REQ-941 part 1 (T-5145), version 0.13.0

  The labour contract register row (`hr_contract_register`) gains the optional terms of the contract
  (`position_id`, `unit_id`, `salary`, `probation_*`, `work_place`) and `source` (`hiring` or `card`);
  `hr_assignment.opening_order_id` is no longer required (a row opened from the card has no order).
  The approval of a contract posts the terms and `source` = "hiring". The manifest declares
  `min_data_version` = this version: a write is validated against the tenant's ACTIVE definition, so
  a tenant that has not upgraded would refuse the new columns; until it upgrades every HR route
  answers 503 `module_upgrade_required` (decision 0055 D5). No data step: the rows posted before carry
  none of the new fields and stay valid.

  ## B7 (T-4431), version 0.12.0

  The pack ships the process `hr_order_approval` (one approval-stage task, `approval_route`), started by
  `Letflow.Modules.Hr.OrderApproval` when the module has a stored approval route (mode by process roles).

  ## T-4742, version 0.11.0

  The card gets the archive fields (`archived`, `archived_at`, `archived_by`, `archive_reason`); the routes
  `POST /employees/:id/archive|restore`. No delete of a card (owner answer В9, 7 Dec 2026).

  ## H7-1 (T-4442), no version change

  Adds the module setting `unlinked_kinds` (`Letflow.Modules.Hr.Settings`, start value `["bonus",
  "weekend_work", "overtime", "business_trip", "transfer"]` -- the kinds written by hand, REQ-940;
  stored in the tenant row, so the manifest declares no schema: a generic settings write would replace the whole map)
  and the route `GET /employees/:id/documents` (the orders of one card).

  ## H7-2 (T-4443), no version change

  Adds the module permission `:HrOrdersSignRead` (the director's read of orders waiting for
  signature; never by an administrator's catch-all) and the three routes under
  `/orders-for-signature` (list, one order, print without a state change). Since T-4555 the
  permission is granted to a role through the tenant overlay, not through a per-user list.

  ## H3 B5 (T-4434), version 0.3.0

  The card carries the tax-deduction ticks (nine yes/no fields and the date of the statement,
  D-267, В11); the pack is regenerated (0.4.0) and `PUT /employees/:id/deductions` writes them.

  ## H8-1 (T-4775), version 0.11.0

  The kind `transfer` of the order registry (the К series, one working card) with its data checks
  and its KZ default print template `hr_order_transfer`. A new kind and a new print form are a
  module change, so the version moves from 0.10.0 to 0.11.0. The version is a stamp here: the
  module has no per-module upgrade hook (`on_upgrade/2` is not a callback of
  `Letflow.Modules.Module`), and the kind adds no type, no route and no permission.
  """

  @behaviour Letflow.Modules.Module

  import Letflow.Modules.Module, only: [defmanifest: 1]

  alias Letflow.Modules.EntityActivation
  alias Letflow.Modules.Hr.OrderKinds
  alias Letflow.Modules.TenantModule
  alias Letflow.NumberSequences
  alias Letflow.Repo

  # Must stay equal to `manages_entity_types` in the manifest below (defmanifest takes literals).
  @types [
    "hr_employee_card",
    "hr_company_signer",
    "hr_order",
    "hr_order_reg_ls",
    "hr_order_reg_k",
    "hr_order_reg_p",
    "hr_time_record",
    "hr_timesheet_month",
    "hr_hiring_application",
    "hr_contract",
    "hr_contract_register",
    "hr_assignment",
    "hr_dismissal_document",
    "hr_notice_register",
    "hr_leave_application",
    "hr_leave_movement"
  ]

  # {series, period, suffix}: Л/С is continuous, К and П restart every year (design 4.2).
  @series_defs [{"ls", "none", "Л/С"}, {"k", "year", "К"}, {"p", "year", "П"}]

  # T-4555: the per-user lists of the earlier HR build (the Chief HR Officers and the director's
  # order signers). They are gone with the permissions they carried; the install drops the keys.
  @legacy_keys ["hr_officers", "hr_order_signers"]

  @doc "The entity types of the module (also the types restricted at install)."
  @spec entity_types() :: [String.t()]
  def entity_types, do: @types

  @impl true
  defmanifest(
    id: "hr",
    version: "0.19.0",
    min_upgradable_from: "0.1.0",
    min_data_version: "0.19.0",
    depends_on: ["org"],
    pack: "modules/hr/pack.json",
    permissions: [],
    role_grants: %{},
    required_roles: [],
    settings_schema: nil,
    route_policies: [],
    manages_entity_types: [
      "hr_employee_card",
      "hr_company_signer",
      "hr_order",
      "hr_order_reg_ls",
      "hr_order_reg_k",
      "hr_order_reg_p",
      "hr_time_record",
      "hr_timesheet_month",
      "hr_hiring_application",
      "hr_contract",
      "hr_contract_register",
      "hr_assignment",
      "hr_dismissal_document",
      "hr_notice_register",
      "hr_leave_application",
      "hr_leave_movement"
    ],
    # REQ-550 slice I6 (0067 OP-1, owner choice C2): the types this module keeps closed — every
    # type that carries a lifecycle and every part of it. A tenant may not add `x_` fields to them
    # until the module gives the freeze predicate (slice I2b). Master data stays open.
    non_extensible_entity_types: [
      "hr_assignment",
      "hr_contract",
      "hr_contract_register",
      "hr_dismissal_document",
      "hr_employee_card",
      "hr_hiring_application",
      "hr_leave_application",
      "hr_leave_movement",
      "hr_notice_register",
      "hr_order",
      "hr_order_reg_k",
      "hr_order_reg_ls",
      "hr_order_reg_p",
      "hr_time_record",
      "hr_timesheet_month"
    ],
    scope_declarations: %{
      "hr_employee_card" => :tenant_wide,
      "hr_company_signer" => :tenant_wide,
      "hr_order" => :tenant_wide,
      "hr_order_reg_ls" => :tenant_wide,
      "hr_order_reg_k" => :tenant_wide,
      "hr_order_reg_p" => :tenant_wide,
      "hr_time_record" => :tenant_wide,
      "hr_timesheet_month" => :tenant_wide,
      "hr_hiring_application" => :tenant_wide,
      "hr_contract" => :tenant_wide,
      "hr_contract_register" => :tenant_wide,
      "hr_assignment" => :tenant_wide,
      "hr_dismissal_document" => :tenant_wide,
      "hr_notice_register" => :tenant_wide,
      "hr_leave_application" => :tenant_wide,
      "hr_leave_movement" => :tenant_wide
    },
    import_functions: [],
    # T-4634: the module's side-menu items, answered by GET /api/v1/me/menu (docs/bp/platform-side-menu.md).
    menu: [
      %{
        key: "hr.hr",
        order: 10,
        label: %{"en" => "HR", "ru" => "Кадры", "kk" => "Кадрлар"}
      },
      %{
        key: "hr.hiring",
        parent: "hr.hr",
        order: 10,
        label: %{"en" => "Hiring", "ru" => "Наём", "kk" => "Жалдау"}
      },
      %{
        key: "hr.staff_records",
        parent: "hr.hr",
        order: 20,
        label: %{"en" => "Staff records", "ru" => "Кадровый учёт", "kk" => "Кадрлық есеп"}
      },
      %{
        key: "hr.time_and_payroll",
        parent: "hr.hr",
        order: 30,
        label: %{
          "en" => "Time and payroll",
          "ru" => "Время и зарплата",
          "kk" => "Уақыт және жалақы"
        }
      },
      %{
        key: "hr.employees",
        parent: "hr.staff_records",
        order: 10,
        route: "/admin/hr/employees",
        permission: :HrAccess,
        label: %{"en" => "Employees (HR)", "ru" => "Сотрудники (HR)", "kk" => "Қызметкерлер (HR)"}
      },
      %{
        key: "hr.orders",
        parent: "hr.staff_records",
        order: 20,
        route: "/admin/hr/orders",
        permission: :HrAccess,
        label: %{"en" => "Orders", "ru" => "Приказы", "kk" => "Бұйрықтар"}
      },
      %{
        # T-4699 (owner 15 Dec 2026): the director's read of the SAME register, no screen of its own.
        key: "hr.orders_for_signature",
        parent: "hr.staff_records",
        order: 22,
        route: "/admin/hr/orders?filter=signature",
        permission: :HrOrdersSignRead,
        label: %{
          "en" => "Orders waiting for signature",
          "ru" => "Приказы, ожидающие подписи",
          "kk" => "Қол қоюды күтетін бұйрықтар"
        }
      },
      %{
        key: "hr.series",
        parent: "hr.staff_records",
        order: 25,
        route: "/admin/hr/series",
        permission: :HrAccess,
        label: %{
          "en" => "Order numbering",
          "ru" => "Нумерация приказов",
          "kk" => "Бұйрықтарды нөмірлеу"
        }
      },
      %{
        key: "hr.timesheets",
        parent: "hr.time_and_payroll",
        order: 30,
        route: "/hr/timesheets",
        permission: :HrAccess,
        label: %{"en" => "Timesheet", "ru" => "Табель", "kk" => "Табель"}
      },
      %{
        # T-4830 (HR slice H9, build row H9-3): the working calendar of a year is a page of the
        # module, so it is an entry of the side menu (the owner checklist 6 and 22: a page is
        # reached from the menu, never by typing its address). It sits with the timesheet, which
        # is worked from it: the group is the time of the company.
        key: "hr.calendar",
        parent: "hr.time_and_payroll",
        order: 15,
        route: "/admin/hr/calendar",
        permission: :HrAccess,
        label: %{
          "en" => "Working calendar",
          "ru" => "Рабочий календарь",
          "kk" => "Жұмыс күнделі"
        }
      },
      %{
        key: "hr.hirings",
        parent: "hr.hiring",
        order: 40,
        route: "/admin/hr/hirings",
        permission: :HrAccess,
        label: %{"en" => "Hirings", "ru" => "Наймы", "kk" => "Жалдаулар"}
      },
      %{
        key: "hr.registers",
        parent: "hr.staff_records",
        order: 50,
        route: "/admin/hr/registers/contracts",
        permission: :HrAccess,
        label: %{"en" => "Registers (HR)", "ru" => "Реестры (HR)", "kk" => "Реестрлер (HR)"}
      }
    ]
  )

  @impl true
  def router, do: Letflow.Modules.Hr.Router

  @impl true
  def print_names(form),
    do:
      Letflow.Modules.Hr.CardPrint.print_names(form) ||
        Letflow.Modules.Hr.OrderPrint.print_names(form)

  @impl true
  def on_install(prefix, _settings, ctx) do
    with :ok <- EntityActivation.activate_and_promote(prefix, ctx, @types),
         :ok <- create_series(prefix) do
      with :ok <- create_contract_series(prefix),
           :ok <- create_notice_series(prefix),
           :ok <- drop_legacy_officers(prefix),
           do: restrict_types(prefix)
    end
  end

  # T-5441: a type added by a later version must be restricted in an upgraded tenant too:
  # `on_install/3` is not re-run on upgrade, `ensure_seeds/2` is (upgrade apply, boot, the
  # ensure-seeds route). Insert-only: a restriction row is never removed and no grant is written.
  @impl true
  def ensure_seeds(prefix, _ctx), do: restrict_types(prefix)

  # T-4555: the Chief HR Officer list is gone, and so is the director's order-signers list with
  # it; the legacy keys of a tenant installed before this change are dropped here (the product has
  # no per-module upgrade hook, so the install is the step that cleans the row). The keys are never
  # read any more, so they can widen nobody.
  defp drop_legacy_officers(prefix) do
    case Repo.get_by(TenantModule, [module_id: "hr", status: :active], prefix: prefix) do
      %TenantModule{settings: settings} = row ->
        if is_map(settings) and Enum.any?(@legacy_keys, &Map.has_key?(settings, &1)) do
          settings = Enum.reduce(@legacy_keys, settings, &Map.delete(&2, &1))

          row
          |> TenantModule.settings_changeset(%{settings: settings})
          |> Repo.update(prefix: prefix)
          |> case do
            {:ok, _} -> :ok
            {:error, reason} -> {:error, reason}
          end
        else
          :ok
        end

      nil ->
        :ok
    end
  end

  # T-4433 (H3 B1, design 3 step 2): the contract series, no period (contracts count from the
  # creation of the company, BA decision). Idempotent like `create_series/1`.
  defp create_contract_series(prefix) do
    case NumberSequences.fetch_binding("hr_contract_register", prefix) do
      {:ok, _existing} ->
        :ok

      :none ->
        attrs = %{
          key: "hr.contract",
          entity_type: "hr_contract_register",
          prefix: "HR",
          padding: 2,
          period: "none"
        }

        case NumberSequences.create_definition(attrs, prefix, module_id: "hr") do
          {:ok, _definition} -> :ok
          {:error, reason} -> {:error, {:series_definition_failed, "contract", reason}}
        end
    end
  end

  # T-4451 (H4-1, design D3): the number series of the employer's notice, restarting each year.
  # Idempotent like `create_series/1`.
  defp create_notice_series(prefix) do
    case NumberSequences.fetch_binding("hr_notice_register", prefix) do
      {:ok, _existing} ->
        :ok

      :none ->
        attrs = %{
          key: "hr.notice",
          entity_type: "hr_notice_register",
          prefix: "HR",
          padding: 2,
          period: "year"
        }

        case NumberSequences.create_definition(attrs, prefix, module_id: "hr") do
          {:ok, _definition} -> :ok
          {:error, reason} -> {:error, {:series_definition_failed, "notice", reason}}
        end
    end
  end

  # T-4424 (H2 B1, design 4.2, P-3): one number definition per HR series, bound to its register
  # type. `hr.order.ls` has no period and the suffix Л/С; `hr.order.k` and `hr.order.p` restart
  # every year. Idempotent: a series that already has a definition is left as it is.
  defp create_series(prefix) do
    Enum.reduce_while(@series_defs, :ok, fn {series, period, suffix}, :ok ->
      {:ok, type} = OrderKinds.register_type(series)

      case NumberSequences.fetch_binding(type, prefix) do
        {:ok, _existing} ->
          {:cont, :ok}

        :none ->
          attrs = %{
            key: OrderKinds.definition_key(series),
            entity_type: type,
            prefix: "HR",
            padding: 2,
            period: period,
            suffix: suffix
          }

          case NumberSequences.create_definition(attrs, prefix, module_id: "hr") do
            {:ok, _definition} -> {:cont, :ok}
            {:error, reason} -> {:halt, {:error, {:series_definition_failed, series, reason}}}
          end
      end
    end)
  end

  # One restriction row per HR type, no grant row (design 3.3).
  defp restrict_types(prefix) do
    now = DateTime.utc_now()

    entries =
      Enum.map(@types, fn type ->
        %{id: Ecto.UUID.bingenerate(), entity_type: type, inserted_at: now, updated_at: now}
      end)

    {_count, _} =
      Repo.insert_all("entity_type_restrictions", entries,
        on_conflict: :nothing,
        conflict_target: [:entity_type],
        prefix: prefix
      )

    :ok
  end
end

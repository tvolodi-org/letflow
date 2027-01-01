defmodule Letflow.Modules.Hr.InstallTest do
  @moduledoc """
  T-4404 (HR slice H1, build task B1; design `docs/bp/hr/h1-module-shell.md` sections 3.3, 4.1):
  the install of module `hr` on a real provisioned tenant. The install goes through the real
  `Letflow.Routers.TenantModules` (`POST /`).

  `async: false`: tenant provisioning switches the sandbox to `:auto` and the install runs DDL.
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Plug.Conn

  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EntityDefinition
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.TypeAccess
  alias Letflow.Modules.Hr
  alias Letflow.Modules.TenantModule
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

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
  @install_opts Letflow.Routers.TenantModules.init([])

  setup do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: "t4404-hr")

    on_exit(fn ->
      Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^tenant.tenant_id))

      Repo.delete_all(
        from(b in SolutionPackArtefactBase, where: b.tenant_id == ^tenant.tenant_id)
      )

      Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^tenant.tenant_id))
    end)

    {:ok, _seeded} = EventTypes.seed!(tenant.schema_name)
    {:ok, tenant_id: tenant.tenant_id, schema: tenant.schema_name}
  end

  defp install(tenant_id, module_id) do
    Plug.Test.conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4404 install test"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4404-hr-install-fixed-trace")
    |> Letflow.Routers.TenantModules.call(@install_opts)
  end

  defp restricted(schema) do
    Repo.all(
      from(r in "entity_type_restrictions", select: r.entity_type, order_by: r.entity_type),
      prefix: schema
    )
  end

  test "I-1: hr is refused while org is not installed", ctx do
    conn = install(ctx.tenant_id, "hr")
    assert conn.status in 400..499, conn.resp_body

    refute Repo.exists?(from(m in TenantModule, where: m.module_id == "hr"), prefix: ctx.schema)
    assert restricted(ctx.schema) == []
  end

  test "I-2: install activates the sixteen types, manages them and writes one restriction row each",
       ctx do
    assert install(ctx.tenant_id, "org").status == 201
    conn = install(ctx.tenant_id, "hr")
    assert conn.status == 201, conn.resp_body

    active =
      Repo.all(
        from(d in EntityDefinition,
          where: d.name in ^@types and d.status == :active,
          select: d.name,
          order_by: d.name
        ),
        prefix: ctx.schema
      )

    assert active == Enum.sort(@types)
    assert restricted(ctx.schema) == Enum.sort(@types)
    assert Hr.entity_types() == @types
    assert %{} = ManagedTypes.owner_for!(Hr)

    # no grant row: nobody (a tenant administrator included) is let past the restriction
    assert Repo.all(from(g in "user_entity_type_grants", select: g.entity_type),
             prefix: ctx.schema
           ) == []
  end

  test "I-3: an administrator without a grant is refused the HR types, as for an unknown type",
       ctx do
    assert install(ctx.tenant_id, "org").status == 201
    assert install(ctx.tenant_id, "hr").status == 201

    admin = Ecto.UUID.generate()

    for type <- @types do
      assert {:ok, :denied} = TypeAccess.authorized?(admin, type, ctx.schema)
    end
  end

  test "I-4: install binds the three HR series, the contract and the notice series to their register types",
       ctx do
    assert install(ctx.tenant_id, "org").status == 201
    assert install(ctx.tenant_id, "hr").status == 201

    rows =
      Letflow.NumberSequences.list_definitions(ctx.schema)
      |> Enum.map(&{&1.key, &1.entity_type, &1.prefix, &1.padding, &1.period, &1.suffix})

    assert rows == [
             {"hr.contract", "hr_contract_register", "HR", 2, "none", nil},
             {"hr.notice", "hr_notice_register", "HR", 2, "year", nil},
             {"hr.order.k", "hr_order_reg_k", "HR", 2, "year", "К"},
             {"hr.order.ls", "hr_order_reg_ls", "HR", 2, "none", "Л/С"},
             {"hr.order.p", "hr_order_reg_p", "HR", 2, "year", "П"}
           ]

    # hr_order itself is unbound: a draft has no number
    assert Letflow.NumberSequences.fetch_binding("hr_order", ctx.schema) == :none
  end

  test "I-5: a module id only lets a type managed by THAT module be bound", ctx do
    assert install(ctx.tenant_id, "org").status == 201
    assert install(ctx.tenant_id, "hr").status == 201

    attrs = %{key: "x.other", entity_type: "hr_order", prefix: "X", padding: 2, period: "none"}

    assert {:error, :entity_type_managed} =
             Letflow.NumberSequences.create_definition(attrs, ctx.schema)

    assert {:error, :entity_type_managed} =
             Letflow.NumberSequences.create_definition(attrs, ctx.schema, module_id: "org")

    assert {:ok, _} =
             Letflow.NumberSequences.create_definition(attrs, ctx.schema, module_id: "hr")
  end
end

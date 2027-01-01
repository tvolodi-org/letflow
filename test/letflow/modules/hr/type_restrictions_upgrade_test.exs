defmodule Letflow.Modules.Hr.TypeRestrictionsUpgradeTest do
  @moduledoc """
  T-5441 (security audit T-5436, HIGH 1): the HR record types of an upgraded tenant must be
  restricted like the types of a fresh install. `Letflow.Modules.Hr.ensure_seeds/2` is the step of
  the upgrade apply, the boot repair and the ensure-seeds route; the tenant migration 20261229000002
  repairs the tenants already upgraded. The attacker is a role without `HrAccess` querying
  `POST /api/v1/entities/query`.

  `async: false`: tenant provisioning switches the sandbox to `:auto` and the install runs DDL.
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Plug.Conn

  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Records
  alias Letflow.Modules.Hr
  alias Letflow.Modules.TenantModule
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @version 20_261_229_000_002
  @migration Letflow.Repo.Migrations.BackfillHrTypeRestrictions
  @file_name "20261229000002_backfill_hr_type_restrictions.exs"

  # The types whose rows carry salaries, as named by the audit; a tenant upgraded from an older
  # version lacks the restriction row of every type added after its install.
  @lost ["hr_contract", "hr_contract_register", "hr_order"]
  @roles ["TASK_WORKER", "PROCESS_OPERATOR", "PROCESS_DESIGNER", "TENANT_AUDITOR"]
  @modules_opts Letflow.Routers.TenantModules.init([])
  @entities_opts Letflow.Routers.Entities.init([])

  # The operator query of the pull request: hr types with a definition and no restriction row.
  defp unrestricted(schema) do
    %{rows: rows} =
      Repo.query!(
        ~s|SELECT DISTINCT d.name FROM "#{schema}".entity_definitions d | <>
          ~s|WHERE d.name = ANY($1) AND NOT EXISTS (SELECT 1 FROM "#{schema}".entity_type_restrictions r | <>
          ~s|WHERE r.entity_type = d.name) ORDER BY d.name|,
        [Hr.entity_types()]
      )

    List.flatten(rows)
  end

  setup do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: "t5441-hr")

    on_exit(fn ->
      Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^tenant.tenant_id))

      Repo.delete_all(
        from(b in SolutionPackArtefactBase, where: b.tenant_id == ^tenant.tenant_id)
      )

      Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^tenant.tenant_id))
    end)

    unless Code.ensure_loaded?(@migration) do
      Code.require_file(Path.join([:code.priv_dir(:letflow), "repo", "migrations", @file_name]))
    end

    {:ok, _} = EventTypes.seed!(tenant.schema_name)
    ctx = %{tenant_id: tenant.tenant_id, schema: tenant.schema_name}
    assert admin(ctx, "/", %{"module_id" => "org"}).status == 201
    {:ok, ctx}
  end

  defp admin(ctx, path, body) do
    Plug.Test.conn(:post, path)
    |> Map.put(:body_params, Map.put_new(body, "rationale", "T-5441 test"))
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: ctx.tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:scoped_opts, prefix: ctx.schema)
    |> assign(:trace_id, "t5441-trace")
    |> Letflow.Routers.TenantModules.call(@modules_opts)
  end

  defp query(ctx, role, type) do
    Plug.Test.conn(:post, "/query")
    |> Map.put(:body_params, %{"entity_type" => type})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: ctx.tenant_id,
      roles: [role]
    })
    |> assign(:scoped_opts, prefix: ctx.schema)
    |> assign(:trace_id, "t5441-trace")
    |> Letflow.Routers.Entities.call(@entities_opts)
  end

  defp install_hr_with_salary!(ctx) do
    assert admin(ctx, "/", %{"module_id" => "hr"}).status == 201

    attrs = %{
      entity_type: "hr_order",
      field_values: %{
        "kind" => "bonus",
        "series" => "k",
        "state" => "draft",
        "order_date" => "2026-03-01",
        "body" => "salary 150000"
      },
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: invented record)
    {:ok, _} = Records.create_record(attrs, ctx.schema, ManagedTypes.owner_for!(Hr))
  end

  # The state an upgrade from an older version leaves: the newer types have no restriction row.
  defp lose_restrictions!(ctx) do
    {count, _} =
      Repo.delete_all(
        from(r in "entity_type_restrictions", where: r.entity_type in ^@lost),
        prefix: ctx.schema
      )

    assert count == length(@lost)
    assert unrestricted(ctx.schema) == @lost
    # the leak: the salary row is readable by a role without HrAccess
    assert [_ | _] = items(ctx, "TASK_WORKER", "hr_order")
  end

  defp items(ctx, role, type) do
    conn = query(ctx, role, type)
    assert conn.status == 200, conn.resp_body
    Jason.decode!(conn.resp_body)["items"]
  end

  defp assert_refused(ctx) do
    for role <- @roles, type <- @lost do
      assert items(ctx, role, type) == [], "#{role} reads #{type}"
    end

    refute query(ctx, "TASK_WORKER", "hr_order").resp_body =~ "150000"
    assert unrestricted(ctx.schema) == []
  end

  defp age!(ctx) do
    {1, _} =
      Repo.update_all(
        from(m in TenantModule, where: m.module_id == "hr"),
        [
          set: [
            version: "0.17.0",
            manifest_hash: String.duplicate("7", 64),
            accepted_manifest_hashes: []
          ]
        ],
        prefix: ctx.schema
      )
  end

  test "U-1 the upgrade apply restricts the HR types: a role without HrAccess reads nothing",
       ctx do
    install_hr_with_salary!(ctx)
    lose_restrictions!(ctx)
    age!(ctx)

    plan = admin(ctx, "/hr/upgrade/plan", %{})
    assert plan.status == 200, plan.resp_body
    report = Jason.decode!(plan.resp_body)

    applied =
      admin(ctx, "/hr/upgrade", %{"plan_hash" => report["plan_hash"], "ack_destructive" => []})

    assert applied.status == 200, applied.resp_body
    assert_refused(ctx)
  end

  test "U-2 ensure-seeds (the repair of a current tenant, also run on boot) restricts them",
       ctx do
    install_hr_with_salary!(ctx)
    lose_restrictions!(ctx)

    conn = admin(ctx, "/hr/ensure-seeds", %{})
    assert conn.status == 200, conn.resp_body
    assert_refused(ctx)

    # idempotent, and never a grant
    assert admin(ctx, "/hr/ensure-seeds", %{}).status == 200

    assert Repo.all(from(g in "user_entity_type_grants", select: g.entity_type),
             prefix: ctx.schema
           ) == []
  end

  defp migrate(schema) do
    Ecto.Migrator.run(Repo, [{@version, @migration}], :down,
      all: true,
      prefix: schema,
      log: false
    )

    Ecto.Migrator.run(Repo, [{@version, @migration}], :up, all: true, prefix: schema, log: false)
  end

  test "M-1 the migration repairs a tenant already upgraded", ctx do
    install_hr_with_salary!(ctx)
    lose_restrictions!(ctx)

    migrate(ctx.schema)
    assert_refused(ctx)

    migrate(ctx.schema)
    assert unrestricted(ctx.schema) == []
  end

  test "M-2 the migration writes nothing in a tenant without the module hr", ctx do
    migrate(ctx.schema)

    assert Repo.all(
             from(r in "entity_type_restrictions",
               where: like(r.entity_type, "hr\\_%"),
               select: 1
             ),
             prefix: ctx.schema
           ) == []
  end

  test "M-3 the migration is registered and lists every HR type of the module", _ctx do
    assert {@version, @migration} in Letflow.TenantProvisioning.tenant_scoped_migrations()
    assert Enum.sort(@migration.types()) == Enum.sort(Hr.entity_types())
  end
end

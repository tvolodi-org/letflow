defmodule Letflow.Engine.ModuleCallSystemActivatorTest do
  @moduledoc """
  T-3555 (decision 0094 amendment C): the module SYSTEM activator signs a `module_call` only for
  that module's own unmodified shipped row, and the run accepts the signature only for such a row.
  `async: false`: module installs and DDL.
  """
  use Letflow.DataCase, async: false

  import Ecto.Query
  import Plug.Conn
  import Plug.Test

  alias Letflow.Definitions
  alias Letflow.Definitions.{OwnerStamp, ProcessDefinition}
  alias Letflow.{Engine, Identity, Repo}
  alias Letflow.Entities.ManagedTypes
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.LedgerPostFixture, as: PFx
  alias Letflow.Modules.ProcessActivator

  @system "00000000-0000-0000-0000-000000007130"
  @unstamped [:owner_module, :owner_module_version, :owner_manifest_hash, :owner_body_hash]

  setup do: %{ctx: PFx.case!("t3555", [])}

  # START -> SERVICE_TASK `post` (a module_call of `plain`) -> END.
  defp graph(note \\ "shipped") do
    call = %{"function" => "fixture_ledger_post.plain", "args" => %{"note" => %{"const" => note}}}

    post = %{
      "id" => "post",
      "node_type" => "SERVICE_TASK",
      "attributes" => %{"module_call" => call}
    }

    ends = for type <- ["START", "END"], do: %{"id" => type, "node_type" => type}

    edges =
      for {a, b} <- [{"START", "post"}, {"post", "END"}],
          do: %{"id" => a <> b, "source" => a, "target" => b}

    %{"nodes" => [post | ends], "edges" => edges}
  end

  # `:shipped` is a row as a module install writes it; `:tenant` has no stamp.
  defp row!(ctx, owner, graph, opts \\ []) do
    attrs =
      Map.merge(
        %{name: Fx.unique("t3555"), version: "1.0", graph: graph, created_by: ctx.completer.id},
        Map.new(opts)
      )

    owner =
      if owner == :shipped,
        do: ManagedTypes.module_owner(Letflow.Modules.FixtureLedgerPost),
        else: owner

    {:ok, row} = Definitions.create_owned(attrs, [prefix: ctx.schema], owner)
    row
  end

  defp system!(ctx) do
    {:ok, authority} = ProcessActivator.system_authority(ctx.schema)
    authority
  end

  defp activate(ctx, row),
    do: Definitions.activate(row.id, prefix: ctx.schema, activator: system!(ctx))

  defp activate!(ctx, row) do
    {:ok, %{definition: definition}} = activate(ctx, row)
    definition
  end

  # A raw write past the row guard trigger: what no product path can do.
  defp tamper!(ctx, row, changes) do
    table = ~s("#{ctx.schema}"."process_definitions")
    Repo.query!("ALTER TABLE #{table} DISABLE TRIGGER USER")
    query = from(d in ProcessDefinition, where: d.id == ^row.id)
    {1, _} = Repo.update_all(query, [set: changes], prefix: ctx.schema)
    Repo.query!("ALTER TABLE #{table} ENABLE TRIGGER USER")
    reload(ctx, row)
  end

  defp reload(ctx, row), do: Repo.get!(ProcessDefinition, row.id, prefix: ctx.schema)

  defp start(ctx, target, opts \\ [module_start: true]) do
    attrs = %{
      initial_variables: %{},
      actor_id: ctx.completer.id,
      idempotency_key: Fx.unique("t3555")
    }

    Engine.create(Map.merge(attrs, target), [prefix: ctx.schema] ++ opts)
  end

  defp notes(ctx) do
    sql =
      ~s(SELECT field_values->>'note' FROM "#{ctx.schema}"."entity_record_latest" ) <>
        "WHERE entity_type = 'fxlp_note' ORDER BY 1"

    List.flatten(Repo.query!(sql).rows)
  end

  defp uninstall!(ctx),
    do: Repo.query!(~s(UPDATE "#{ctx.schema}"."tenant_modules" SET status = 'uninstalled'))

  defp assert_refused(ctx, row, code \\ :module_call_permission_required) do
    assert {:error, {:platform_calls_invalid, [%{code: ^code}]}} = activate(ctx, row)
    assert %{status: :draft, activated_by: nil} = reload(ctx, row)
  end

  test "the shipped definition switches on by itself and runs; no role is given", %{ctx: ctx} do
    definition = activate!(ctx, row!(ctx, :shipped, graph()))

    assert %{
             "user_id" => @system,
             "roles" => [],
             "permissions" => ["DefinitionsActivate", "EntitiesRecordsWrite", "FxlpPost"]
           } = definition.activated_by

    assert {:ok, _} = start(ctx, %{definition_id: definition.id})
    assert notes(ctx) == ["shipped"]
    assert Identity.list_effective_role_names(@system, prefix: ctx.schema) == []
  end

  test "module code starts it by name; the public route and start do not", %{ctx: ctx} do
    definition = activate!(ctx, row!(ctx, :shipped, graph()))
    assert {:ok, _} = start(ctx, %{definition_name: definition.name})

    caller = %{
      user_id: ctx.completer.id,
      tenant_id: ctx.tenant.tenant_id,
      roles: ["TENANT_ADMIN"]
    }

    assert {:error, :definition_not_found} =
             start(ctx, %{definition_id: definition.id}, auth_context: caller)

    conn =
      conn("POST", "/")
      |> put_req_header("idempotency-key", Fx.unique("t3555"))
      |> assign(:auth_context, caller)
      |> assign(:trace_id, "t3555")

    conn = %{conn | body_params: %{"definition_id" => definition.id, "initial_variables" => %{}}}
    assert Letflow.Routers.Instances.call(conn, Letflow.Routers.Instances.init([])).status == 404
    assert notes(ctx) == ["shipped"]
  end

  test "a new version and a rollback to the older one are accepted only while stamp = graph",
       %{ctx: ctx} do
    v1 = activate!(ctx, row!(ctx, :shipped, graph()))
    v2 = activate!(ctx, row!(ctx, :shipped, graph("v2"), name: v1.name, version: "2.0"))
    assert {:ok, _} = start(ctx, %{definition_name: v1.name})

    rollback = fn version ->
      Definitions.rollback_definition_version(v1.name, version, ctx.completer.id,
        prefix: ctx.schema,
        activator: system!(ctx),
        permission_checker: fn _, _ -> true end,
        event_appender: fn _, _ -> {:ok, %{event_id: Ecto.UUID.generate()}} end
      )
    end

    assert {:ok, _} = rollback.("1.0")
    assert {:ok, _} = start(ctx, %{definition_name: v1.name})
    assert notes(ctx) == ["shipped", "v2"]

    tamper!(ctx, v2, graph: graph("changed"))
    assert {:error, {:platform_calls_invalid, _}} = rollback.("2.0")
    assert reload(ctx, v1).status == :active
  end

  test "activation refuses a tenant copy, also with claimed permissions", %{ctx: ctx} do
    copy = row!(ctx, :tenant, graph())
    assert_refused(ctx, copy)
    # The promotion door asks the same function of a new, unstamped row.
    claimed = Map.put(system!(ctx), :catalogue_permissions, ["FxlpPost", "TenantsManage"])

    assert {:error, {:platform_calls_invalid, _}} =
             Definitions.check_module_calls(copy, ctx.schema, claimed)

    # A claim is replaced by the row's own module permissions: never a platform one.
    shipped = row!(ctx, :shipped, graph())

    assert %{catalogue_permissions: ["FxlpPost"]} =
             Letflow.PlatformFunctions.ShippedModuleAuthority.for_row(claimed, shipped)
  end

  test "activation refuses a modified graph with the old stamp", %{ctx: ctx} do
    row = tamper!(ctx, row!(ctx, :shipped, graph()), graph: graph("changed"))
    assert_refused(ctx, row)
  end

  test "activation refuses a stamp copied by hand onto another graph", %{ctx: ctx} do
    stamp = ctx |> row!(:shipped, graph()) |> Map.take(@unstamped) |> Map.to_list()
    assert_refused(ctx, tamper!(ctx, row!(ctx, :tenant, graph("mine")), stamp))
  end

  test "activation refuses another module's permission", %{ctx: ctx} do
    row = row!(ctx, :shipped, graph())
    assert_refused(ctx, tamper!(ctx, row, owner_module: "fixture_xpost_owner"))
  end

  test "activation refuses a deactivated module", %{ctx: ctx} do
    row = row!(ctx, :shipped, graph())
    uninstall!(ctx)
    assert_refused(ctx, row, :module_call_module_not_installed)
  end

  describe "the run refuses the signature when" do
    for kind <- [:stale_stamp, :no_stamp, :other_module, :new_graph_and_stamp, :role] do
      test "#{kind}", %{ctx: ctx} do
        definition = activate!(ctx, row!(ctx, :shipped, graph()))
        break!(unquote(kind), ctx, definition)

        assert {:error, :entity_write_needs_reactivation} =
                 start(ctx, %{definition_id: definition.id})

        assert notes(ctx) == []
      end
    end

    test "the module is deactivated", %{ctx: ctx} do
      definition = activate!(ctx, row!(ctx, :shipped, graph()))
      uninstall!(ctx)
      # The engine answers a stamped definition of an uninstalled module as an unknown one.
      assert {:error, :definition_not_found} = start(ctx, %{definition_id: definition.id})
      assert notes(ctx) == []
    end
  end

  defp break!(:stale_stamp, ctx, row),
    do: tamper!(ctx, row, owner_body_hash: String.duplicate("0", 64))

  defp break!(:no_stamp, ctx, row), do: tamper!(ctx, row, Enum.map(@unstamped, &{&1, nil}))

  defp break!(:other_module, ctx, row),
    do: tamper!(ctx, row, owner_module: "fixture_xpost_owner")

  # The row condition holds again, so only the signature (bound to the graph) can refuse.
  defp break!(:new_graph_and_stamp, ctx, row) do
    changed = graph("changed")
    tamper!(ctx, row, graph: changed, owner_body_hash: OwnerStamp.graph_hash(changed))
  end

  # A group that holds a role with the permission, joined by hand.
  defp break!(:role, ctx, _row) do
    admin = Letflow.Support.TokenMintFixture.role_holder!(ctx.schema, ["TENANT_ADMIN"])
    query = from(m in Identity.GroupMember, where: m.user_id == ^admin.id, select: m.group_id)

    for group_id <- Repo.all(query, prefix: ctx.schema),
        do: {:ok, _} = Identity.add_group_member(group_id, @system, prefix: ctx.schema)

    assert Identity.list_effective_role_names(@system, prefix: ctx.schema) != []
  end
end

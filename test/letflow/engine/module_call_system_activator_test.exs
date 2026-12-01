defmodule Letflow.Engine.ModuleCallSystemActivatorTest do
  # T-3555 (0094 amendment C): the system activator's signature, at every door and run.
  @moduledoc false
  use Letflow.DataCase, async: false

  import Ecto.Query
  import Plug.Conn
  import Plug.Test

  alias Letflow.{Definitions, Engine, Identity, Repo}
  alias Letflow.Definitions.{ProcessDefinition, Promotion, Startable}
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.LedgerPostFixture, as: PFx
  alias Letflow.Modules.{FixtureLedgerPost, ProcessActivator}
  alias Letflow.PlatformFunctions.ShippedModuleAuthority
  alias Letflow.Routers.Instances

  @system "00000000-0000-0000-0000-000000007130"
  @unstamped [:owner_module, :owner_module_version, :owner_manifest_hash, :owner_body_hash]

  setup do: %{ctx: PFx.case!("t3555", [])}

  defp node(id, type, attributes \\ %{}),
    do: %{"id" => id, "node_type" => type, "attributes" => attributes}

  defp chain(steps) do
    nodes = [node("START", "START")] ++ steps ++ [node("END", "END")]

    edges =
      for [a, b] <- Enum.chunk_every(Enum.map(nodes, & &1["id"]), 2, 1, :discard),
          do: %{"id" => a <> b, "source" => a, "target" => b}

    entry = %{"label" => Map.new(~w(en ru kk), &{&1, "T"}), "group" => "t"}
    %{"nodes" => nodes, "edges" => edges, "entry" => entry}
  end

  defp call(id, function, args),
    do: node(id, "SERVICE_TASK", %{"module_call" => %{"function" => function, "args" => args}})

  defp graph(note \\ "shipped"),
    do: chain([call("post", "fixture_ledger_post.plain", %{"note" => %{"const" => note}})])

  # A graph whose only call is a CORE one (no permission of its own).
  defp core_graph do
    submit = node("submit", "HUMAN_TASK", %{"role" => "SUBMITTER"})
    args = %{"node_id" => %{"const" => "approve"}}
    record = call("self", "approval.record_self_approval", args)
    attrs = %{"role" => "APPROVER", "required_permission" => "FxlpPost"}
    approve = node("approve", "HUMAN_TASK", Map.put(attrs, "distinct_from", ["submit"]))
    chain([submit, record, approve])
  end

  defp row!(ctx, owner, graph, opts \\ []) do
    base = %{name: Fx.unique("t3555"), version: "1.0", created_by: ctx.completer.id}
    attrs = Enum.into(opts, Map.put(base, :graph, graph))
    stamped = Letflow.Entities.ManagedTypes.module_owner(FixtureLedgerPost)
    owner = if owner == :shipped, do: stamped, else: owner
    {:ok, row} = Definitions.create_owned(attrs, [prefix: ctx.schema], owner)
    row
  end

  defp system!(ctx), do: elem(ProcessActivator.system_authority(ctx.schema), 1)

  defp activate(ctx, row),
    do: Definitions.activate(row.id, prefix: ctx.schema, activator: system!(ctx))

  defp activate!(ctx, row), do: elem(activate(ctx, row), 1).definition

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
  defp unstamp, do: Enum.map(@unstamped, &{&1, nil})

  defp start(ctx, target, opts \\ [module_start: true]) do
    attrs = %{initial_variables: %{}, actor_id: ctx.completer.id}
    attrs = Map.put(attrs, :idempotency_key, Fx.unique("t3555"))
    Engine.create(Map.merge(attrs, target), [prefix: ctx.schema] ++ opts)
  end

  defp notes(ctx) do
    from = ~s( FROM "#{ctx.schema}".entity_record_latest ORDER BY 1)
    List.flatten(Repo.query!("SELECT field_values->>'note'" <> from).rows)
  end

  defp uninstall!(ctx),
    do: Repo.query!(~s(UPDATE "#{ctx.schema}"."tenant_modules" SET status = 'uninstalled'))

  defp assert_refused(ctx, row, code \\ :module_call_permission_required) do
    assert {:error, {:platform_calls_invalid, [%{code: ^code}]}} = activate(ctx, row)
    assert %{status: :draft, activated_by: nil} = reload(ctx, row)
  end

  test "the shipped definition switches on by itself and runs; no role is given", %{ctx: ctx} do
    row = row!(ctx, :shipped, graph())
    claimed = Map.put(system!(ctx), :catalogue_permissions, ["TenantsManage"])
    # A claimed permission is replaced by the row's own: never a platform one.
    assert %{catalogue_permissions: ["FxlpPost"]} = ShippedModuleAuthority.for_row(claimed, row)
    definition = activate!(ctx, row)
    permissions = ["DefinitionsActivate", "EntitiesRecordsWrite", "FxlpPost"]

    assert %{"user_id" => @system, "roles" => [], "permissions" => ^permissions} =
             definition.activated_by

    assert {:ok, _} = start(ctx, %{definition_id: definition.id})
    assert {:ok, _} = start(ctx, %{definition_name: definition.name})
    assert notes(ctx) == ["shipped", "shipped"]
    assert Identity.list_effective_role_names(@system, prefix: ctx.schema) == []
    assert %{status: :active} = activate!(ctx, row!(ctx, :shipped, core_graph()))
  end

  test "the route and the menu answer shipped and tampered rows alike", %{ctx: ctx} do
    definition = activate!(ctx, row!(ctx, :shipped, graph()))
    # The control: an entry definition without a call is on this caller's menu.
    control = activate!(ctx, row!(ctx, :tenant, chain([])))

    {user, tenant} = {ctx.completer.id, ctx.tenant.tenant_id}
    caller = %{user_id: user, tenant_id: tenant, roles: ["TENANT_ADMIN"]}

    for state <- [:shipped, :tampered] do
      if state == :tampered, do: tamper!(ctx, definition, unstamp())
      assert route_status(caller, %{"definition_id" => definition.id}) == 404, "#{state}"
      assert route_status(caller, %{"definition_name" => definition.name}) == 404, "#{state}"
      {:ok, menu} = Startable.list(prefix: ctx.schema, auth_context: caller)
      assert Enum.map(menu.items, & &1.name) == [control.name], "#{state}"
    end

    # Module code reaches the tampered row, and is refused by id and by name.
    refused = start(ctx, %{definition_id: definition.id})
    assert refused == {:error, :entity_write_needs_reactivation}
    assert {:error, _} = start(ctx, %{definition_name: definition.name})
    instances = from(i in InstanceProjection, where: i.definition_id == ^definition.id)
    assert {Repo.all(instances, prefix: ctx.schema), notes(ctx)} == {[], []}
  end

  defp route_status(caller, body) do
    conn =
      conn("POST", "/")
      |> put_req_header("idempotency-key", Fx.unique("t3555"))
      |> assign(:auth_context, caller)
      |> assign(:trace_id, "t3555")
      |> Map.put(:body_params, Map.put(body, "initial_variables", %{}))

    Instances.call(conn, Instances.init([])).status
  end

  test "a new version and a rollback are accepted only while stamp = graph", %{ctx: ctx} do
    v1 = activate!(ctx, row!(ctx, :shipped, graph()))
    v2 = activate!(ctx, row!(ctx, :shipped, graph("v2"), name: v1.name, version: "2.0"))
    assert {:ok, _} = start(ctx, %{definition_name: v1.name})

    rollback = fn version ->
      opts = [prefix: ctx.schema, activator: system!(ctx)] ++ doors()
      Definitions.rollback_definition_version(v1.name, version, ctx.completer.id, opts)
    end

    assert {:ok, _} = rollback.("1.0")
    assert {:ok, _} = start(ctx, %{definition_name: v1.name})
    assert notes(ctx) == ["shipped", "v2"]
    tamper!(ctx, v2, graph: graph("changed"))
    assert {:error, {:platform_calls_invalid, _}} = rollback.("2.0")
    assert reload(ctx, v1).status == :active
  end

  defp doors, do: [permission_checker: fn _, _ -> true end, event_appender: &appended/2]
  defp appended(_event, _prefix), do: {:ok, %{event_id: @system}}

  for kind <- [:tenant_copy, :new_graph, :copied_stamp, :other_module, :core_copy] do
    test "activation refuses: #{kind}", %{ctx: ctx} do
      assert_refused(ctx, bad_row(unquote(kind), ctx))
    end
  end

  defp bad_row(:tenant_copy, ctx), do: row!(ctx, :tenant, graph())
  defp bad_row(:core_copy, ctx), do: row!(ctx, :tenant, core_graph())
  defp bad_row(:other_module, ctx), do: break!(:other_module, ctx, row!(ctx, :shipped, graph()))

  defp bad_row(:copied_stamp, ctx) do
    stamp = ctx |> row!(:shipped, chain([])) |> Map.take(@unstamped) |> Map.to_list()
    tamper!(ctx, row!(ctx, :tenant, graph()), stamp)
  end

  defp bad_row(:new_graph, ctx),
    do: tamper!(ctx, row!(ctx, :shipped, graph()), graph: graph("changed"))

  test "the promotion door refuses the copy it writes", %{ctx: ctx} do
    source = Fx.tenant_case!("t3555-src")

    for graph <- [graph(), core_graph()] do
      row = row!(Map.put(source, :completer, source.user), :tenant, graph)
      tamper!(source, row, status: :active)
      opts = [tenant_classifier: fn _ -> :test end, activator: system!(ctx)] ++ doors()
      from_to = [source.tenant.tenant_id, ctx.tenant.tenant_id, row.name, opts]

      assert {:error, {:platform_calls_invalid, [%{code: :module_call_permission_required}]}} =
               apply(Promotion, :promote_active_definition, [ctx.completer.id | from_to])

      assert Repo.get_by(ProcessDefinition, [name: row.name], prefix: ctx.schema) == nil
    end
  end

  test "the reactivate door refuses an unstamped row and signs nothing", %{ctx: ctx} do
    for graph <- [graph(), core_graph()] do
      active = activate!(ctx, row!(ctx, :shipped, graph))
      flag = [needs_reactivation_at: DateTime.utc_now(), needs_reactivation_reason: "t3555"]
      before = tamper!(ctx, active, flag ++ unstamp())
      result = Definitions.reactivate(active.id, prefix: ctx.schema, activator: system!(ctx))
      assert {:error, {:platform_calls_invalid, _}} = result
      assert reload(ctx, active) == before
    end
  end

  test "a deactivated module is refused at activation and at the run", %{ctx: ctx} do
    definition = activate!(ctx, row!(ctx, :shipped, graph()))
    draft = row!(ctx, :shipped, graph())
    uninstall!(ctx)
    assert_refused(ctx, draft, :module_call_module_not_installed)
    # The engine answers a stamped definition of an uninstalled module as an unknown one.
    assert {:error, :definition_not_found} = start(ctx, %{definition_id: definition.id})
    assert notes(ctx) == []
  end

  for kind <- [:stale_stamp, :no_stamp, :other_module, :role] do
    test "the run refuses the signature: #{kind}", %{ctx: ctx} do
      definition = activate!(ctx, row!(ctx, :shipped, graph()))
      break!(unquote(kind), ctx, definition)
      refused = start(ctx, %{definition_id: definition.id})
      assert refused == {:error, :entity_write_needs_reactivation}
      assert notes(ctx) == []
    end
  end

  defp break!(:stale_stamp, ctx, row),
    do: tamper!(ctx, row, owner_body_hash: String.duplicate("0", 64))

  defp break!(:no_stamp, ctx, row), do: tamper!(ctx, row, unstamp())

  defp break!(:other_module, ctx, row),
    do: tamper!(ctx, row, owner_module: "fixture_xpost_owner")

  # A group that holds a role with the permission, joined by hand.
  defp break!(:role, ctx, _row) do
    admin = Letflow.Support.TokenMintFixture.role_holder!(ctx.schema, ["TENANT_ADMIN"])
    query = from(m in Identity.GroupMember, where: m.user_id == ^admin.id, select: m.group_id)

    for group_id <- Repo.all(query, prefix: ctx.schema),
        do: {:ok, _} = Identity.add_group_member(group_id, @system, prefix: ctx.schema)

    assert Identity.list_effective_role_names(@system, prefix: ctx.schema) != []
  end
end

defmodule Letflow.PlatformProcesses.DefinitionV6Test do
  @moduledoc """
  D-270 (BP-PLATFORM-43): version "6" of `platform.register_tenant` is v5 plus the step
  `derive_hostname` between `validate` and `create`.

    * the graph differs from v5 in that node, its two edges, the hostname text of the START node and
      the process description;
    * a v6 instance with an empty hostname and an allowed suffix gets `hostname` = short name + "." +
      first suffix and `hostname_derived` true; an explicit one stays as typed (false); with no
      suffix it stays empty; a refused derived host stops the instance at the step;
    * an instance that started on v5 finishes on its snapshot: its empty hostname stays a no-op.

  `async: false`: the platform tenant pin and the provisioner settings are VM-global.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.Graph
  alias Letflow.Engine
  alias Letflow.Engine.PlatformStepRunner
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.PlatformProcesses.{DefinitionV5, DefinitionV6}
  alias Letflow.Repo
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: PlatformFx

  defp ids(graph, key), do: graph[key] |> Enum.map(& &1["id"]) |> MapSet.new()

  test "v6 is v5 plus the derive_hostname step on the validate -> create edge" do
    v5 = DefinitionV5.graph()
    v6 = DefinitionV6.graph()

    assert DefinitionV6.version() == "6"
    assert DefinitionV6.name() == DefinitionV5.name()

    assert MapSet.difference(ids(v6, "nodes"), ids(v5, "nodes")) ==
             MapSet.new(["derive_hostname"])

    assert MapSet.difference(ids(v6, "edges"), ids(v5, "edges")) == MapSet.new(["e20"])

    wire = fn graph -> MapSet.new(graph["edges"], &{&1["source"], &1["target"]}) end
    refute {"validate", "create"} in wire.(v6)
    assert {"validate", "derive_hostname"} in wire.(v6)
    assert {"derive_hostname", "create"} in wire.(v6)

    other = fn graph, id -> Enum.find(graph["nodes"], &(&1["id"] == id)) end

    for id <- ~w(form_gate tenant_data validate create record_onboarding end) do
      assert other.(v6, id) == other.(v5, id), "node #{id} must be v5's"
    end

    call = other.(v6, "derive_hostname")["attributes"]["platform_call"]
    assert call["function"] == "tenant.derive_hostname"
    assert call["writes"] == %{"hostname" => "string", "hostname_derived" => "boolean"}
    assert is_binary(other.(v6, "derive_hostname")["attributes"]["description"])

    {:ok, graph} = Graph.from_map(v6)
    assert Graph.validate_graph(graph).valid
    assert Graph.validate_node_attributes(graph).valid
    assert Graph.validate_edge_conditions(graph).valid
    assert Graph.validate_flow(graph).valid
  end

  test "v6 types the new variable and the shipped v5 document is untouched" do
    keys = Enum.map(DefinitionV6.variable_schemas(), & &1.variable_key)
    assert "hostname_derived" in keys
    assert Enum.all?(DefinitionV6.variable_schemas(), &is_binary(&1.description))
    refute "hostname_derived" in Enum.map(DefinitionV5.variable_schemas(), & &1.variable_key)
    assert DefinitionV5.version() == "5"
    refute Enum.any?(DefinitionV5.graph()["nodes"], &(&1["id"] == "derive_hostname"))
  end

  test "the hostname hint of the START node says what an empty field does" do
    start = Enum.find(DefinitionV6.graph()["nodes"], &(&1["id"] == "start"))
    host = Enum.find(start["attributes"]["start_inputs"], &(&1["name"] == "hostname"))
    assert host["source"] =~ "derive_hostname"
  end

  test "the BP map shows the same texts as the definition (docs/bp/platform.json)" do
    entry =
      "docs/bp/platform.json"
      |> File.read!()
      |> Jason.decode!()
      |> Enum.find(&(&1["id"] == "BP-PLATFORM-01"))

    shown = entry["definition"]

    assert shown["key"] == DefinitionV6.name()
    assert shown["version"] == DefinitionV6.version()
    assert shown["description"] == DefinitionV6.description()

    assert shown["nodes"] ==
             Enum.map(DefinitionV6.graph()["nodes"], fn node ->
               %{
                 "id" => node["id"],
                 "type" => node["node_type"],
                 "description" => node["attributes"]["description"]
               }
             end)

    assert shown["start_inputs"] == DefinitionV6.start_inputs()
  end

  describe "in the platform tenant" do
    setup do
      previous = Application.get_env(:letflow, Letflow.TenantProvisioner)

      on_exit(fn ->
        if previous,
          do: Application.put_env(:letflow, Letflow.TenantProvisioner, previous),
          else: Application.delete_env(:letflow, Letflow.TenantProvisioner)
      end)

      tenant = Fx.tenant!("t4283-v6")
      PlatformFx.pin!(tenant.tenant_id)
      admin = Fx.user!(tenant.schema_name, "admin")
      Fx.platform_admin!(tenant.schema_name, admin)
      prefix = tenant.schema_name

      activate = fn module ->
        {:ok, draft} =
          Definitions.create_with_variable_schemas(
            Map.put(module.attrs(), :created_by, admin.id),
            module.variable_schemas(),
            prefix: prefix
          )

        Letflow.OutboundAllowFixture.allow_graph!(prefix, module.graph())

        activator =
          Activator.from_auth_context(%{user_id: admin.id, roles: ["PLATFORM_ADMIN"]}, true)

        {:ok, _} = Definitions.activate(draft.id, prefix: prefix, activator: activator)
        draft
      end

      start = fn draft, variables ->
        {:ok, result} =
          Engine.create(
            %{
              definition_id: draft.id,
              initial_variables: variables,
              actor_id: admin.id,
              idempotency_key: Ecto.UUID.generate()
            },
            prefix: prefix,
            auth_context: %{
              user_id: admin.id,
              tenant_id: tenant.tenant_id,
              roles: ["PLATFORM_ADMIN"]
            }
          )

        result.instance_id
      end

      suffixes = fn list ->
        env = Application.get_env(:letflow, Letflow.TenantProvisioner) || []

        Application.put_env(
          :letflow,
          Letflow.TenantProvisioner,
          Keyword.put(env, :allowed_hostname_suffixes, list)
        )
      end

      # validate and derive_hostname are two rounds of the platform step runner; stop before create.
      two_rounds = fn ->
        Enum.each(1..2, fn _ -> PlatformStepRunner.run_due(prefix) end)
      end

      variables = fn instance_id ->
        Repo.get_by!(InstanceProjection, [instance_id: instance_id], prefix: prefix).variables ||
          %{}
      end

      %{
        activate: activate,
        start: start,
        suffixes: suffixes,
        two_rounds: two_rounds,
        variables: variables
      }
    end

    @start %{"slug" => "t4283-shop", "name" => "T4283 Shop"}

    test "empty hostname + two suffixes: the first one, marked derived", ctx do
      ctx.suffixes.(["first.example.test", "second.example.test"])
      id = ctx.start.(ctx.activate.(DefinitionV6), @start)
      ctx.two_rounds.()
      vars = ctx.variables.(id)

      assert vars["hostname"] == "t4283-shop.first.example.test"
      assert vars["hostname_derived"] == true
    end

    test "an explicit hostname stays as typed and is not marked derived", ctx do
      ctx.suffixes.(["first.example.test"])
      typed = Map.put(@start, "hostname", "mine.first.example.test")
      id = ctx.start.(ctx.activate.(DefinitionV6), typed)
      ctx.two_rounds.()
      vars = ctx.variables.(id)

      assert vars["hostname"] == "mine.first.example.test"
      assert vars["hostname_derived"] == false
    end

    test "empty hostname and no suffix: the hostname stays empty", ctx do
      ctx.suffixes.([])
      id = ctx.start.(ctx.activate.(DefinitionV6), @start)
      ctx.two_rounds.()
      vars = ctx.variables.(id)

      refute Map.has_key?(vars, "hostname")
      assert vars["hostname_derived"] == false
    end

    test "a reserved short name is refused at the step and nothing is derived", ctx do
      ctx.suffixes.(["first.example.test"])
      id = ctx.start.(ctx.activate.(DefinitionV6), %{"slug" => "www", "name" => "Reserved"})
      ctx.two_rounds.()
      vars = ctx.variables.(id)

      refute Map.has_key?(vars, "hostname")
      refute Map.has_key?(vars, "tenant_id")
    end

    test "an instance started on v5 keeps v5: no derive step, the hostname stays empty", ctx do
      ctx.suffixes.(["first.example.test"])
      v5 = ctx.activate.(DefinitionV5)
      id = ctx.start.(v5, @start)
      ctx.activate.(DefinitionV6)
      ctx.two_rounds.()
      vars = ctx.variables.(id)

      refute Map.has_key?(vars, "hostname")
      refute Map.has_key?(vars, "hostname_derived")
    end
  end
end

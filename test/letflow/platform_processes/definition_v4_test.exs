defmodule Letflow.PlatformProcesses.DefinitionV4Test do
  @moduledoc """
  T-3301 (START-5a): version "4" of `platform.register_tenant` is v3 plus `form_gate` and the
  `tenant_data` start-form task (design record "process start and forms", sections 8 and 9). It is
  NOT seeded in this slice.

  `async: false`: the platform tenant pin is application configuration, which is VM-global.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.Graph
  alias Letflow.Engine
  alias Letflow.Engine.Task
  alias Letflow.PlatformProcesses.{DefinitionV3, DefinitionV4}
  alias Letflow.Repo
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: PlatformFx

  @form_keys ~w(slug name hostname realm_id admin_email tenant_type language)

  defp nodes(graph), do: Map.new(graph["nodes"], &{&1["id"], &1})

  defp wire(graph),
    do:
      MapSet.new(
        graph["edges"],
        &{&1["source"], &1["target"], &1["condition"], &1["is_default"]}
      )

  test "v4 is v3 with the form gate and the tenant data task between START and validate" do
    v3 = DefinitionV3.graph()
    v4 = DefinitionV4.graph()

    assert Map.drop(nodes(v4), ["form_gate", "tenant_data"]) == nodes(v3)

    assert MapSet.difference(wire(v3), wire(v4)) ==
             MapSet.new([{"start", "validate", nil, nil}])

    assert MapSet.difference(wire(v4), wire(v3)) ==
             MapSet.new([
               {"start", "form_gate", nil, nil},
               {"form_gate", "validate", "variables.slug != null", nil},
               {"form_gate", "tenant_data", nil, true},
               {"tenant_data", "validate", nil, nil}
             ])

    assert {DefinitionV4.name(), DefinitionV4.version(), DefinitionV4.start_permission()} ==
             {DefinitionV3.name(), "4", "TenantsManage"}

    assert DefinitionV4.variable_schemas() == DefinitionV3.variable_schemas()
  end

  test "the tenant data task is the start form, assigned to the starter, with the form of section 9" do
    attributes = nodes(DefinitionV4.graph())["tenant_data"]["attributes"]

    assert %{"start_form" => true, "assignee_type" => "STARTER"} = attributes
    assert attributes["completer_inputs"] == @form_keys

    schema = attributes["form_schema"]
    assert Enum.sort(Map.keys(schema["properties"])) == Enum.sort(@form_keys)
    assert schema["required"] == ["slug", "name"]
    assert schema["properties"]["tenant_type"]["enum"] == ["test", "production"]
    assert schema["properties"]["language"]["enum"] == ["ru", "kk", "en"]
    assert Enum.all?(Map.values(schema["properties"]), &is_binary(&1["title"]))

    # derived or system-only values are not on the form
    for key <- ~w(provision_realm notify_admin requested_tenant_id tenant_id schema_name),
        do: refute(Map.has_key?(schema["properties"], key))

    assert {:ok, graph} = Graph.from_map(DefinitionV4.graph())
    assert Graph.start_form_node_id(graph) == "tenant_data"
    assert Graph.validate_graph(graph).valid
    assert Graph.validate_node_attributes(graph).valid
    assert Graph.validate_edge_conditions(graph).valid
    assert Graph.validate_flow(graph).valid
  end

  test "v4 is not seeded: nothing in lib/ but the document itself names it" do
    users =
      "lib/**/*.ex"
      |> Path.wildcard()
      |> Enum.filter(&(File.read!(&1) =~ "DefinitionV4"))

    assert users == ["lib/letflow/platform_processes/definition_v4.ex"]
  end

  describe "in the platform tenant" do
    setup do
      tenant = Fx.tenant!("t3301-v4")
      PlatformFx.pin!(tenant.tenant_id)
      admin = Fx.user!(tenant.schema_name, "admin")
      Fx.platform_admin!(tenant.schema_name, admin)
      prefix = tenant.schema_name

      {:ok, draft} =
        Definitions.create_with_variable_schemas(
          Map.put(DefinitionV4.attrs(), :created_by, admin.id),
          DefinitionV4.variable_schemas(),
          prefix: prefix
        )

      Letflow.OutboundAllowFixture.allow_graph!(prefix, DefinitionV4.graph())

      activator =
        Activator.from_auth_context(%{user_id: admin.id, roles: ["PLATFORM_ADMIN"]}, true)

      assert {:ok, %{already_active: false}} =
               Definitions.activate(draft.id, prefix: prefix, activator: activator)

      start = fn variables ->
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

        tasks =
          Task
          |> where([t], t.instance_id == ^result.instance_id)
          |> Repo.all(prefix: prefix)

        {result, tasks}
      end

      %{prefix: prefix, admin: admin, start: start}
    end

    test "a start with a slug (the API doors) skips the form", ctx do
      {result, tasks} = ctx.start.(%{"slug" => "acme", "name" => "Acme"})

      assert tasks == []
      assert result.current_nodes == ["validate"]
    end

    test "a start with no variables opens the form; its completion goes on to validate", ctx do
      {result, [task]} = ctx.start.(%{})

      assert result.current_nodes == ["tenant_data"]
      assert task.assignee_type == "STARTER"

      assert {:ok, completed} =
               Engine.complete_task(
                 task.id,
                 %{
                   output_variables: %{"slug" => "acme", "name" => "Acme"},
                   actor_id: ctx.admin.id,
                   idempotency_key: Ecto.UUID.generate()
                 },
                 prefix: ctx.prefix
               )

      assert completed.current_nodes == ["validate"]
    end
  end
end

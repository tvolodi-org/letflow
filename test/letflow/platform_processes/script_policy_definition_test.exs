defmodule Letflow.PlatformProcesses.ScriptPolicyDefinitionTest do
  @moduledoc """
  The definition `platform.set_script_policy`, its seed and its start permission (T-3024,
  BP-PLATFORM-04 G2; `docs/design-bp-platform-04.md` section 8). Start requests go through the
  real router with an interactive (OIDC) session or a real API token; the platform step runner is
  run by hand (the poller is off in the test environment). The OIDC verifier is the suite's
  configurable double.

  `async: false`: the platform tenant pin and the verifier setting are VM-global.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Definitions.StartPermission
  alias Letflow.Engine.PlatformStepRunner
  alias Letflow.EventStore.Event
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Identity.Tenant
  alias Letflow.Oidc.ConfigurableTokenVerifierDouble
  alias Letflow.PlatformProcesses.BootSeed
  alias Letflow.PlatformProcesses.ScriptPolicyDefinition, as: Definition
  alias Letflow.PlatformProcesses.Seed
  alias Letflow.Scripts.ScriptPolicy
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: Fixture
  alias Letflow.Support.ScriptPolicyFixture, as: SP
  alias Letflow.Support.TokenMintFixture

  # Version "1" of the document (T-3024): the platform step alone.
  defmodule V1 do
    alias Letflow.PlatformProcesses.ScriptPolicyDefinition, as: Current

    def name, do: Current.name()
    def version, do: "1"
    def variable_schemas, do: Current.variable_schemas()

    def graph do
      graph = Current.graph()

      %{
        "nodes" => Enum.filter(graph["nodes"], &(&1["id"] in ["start", "set_policy", "end"])),
        "edges" => [
          %{"id" => "e1", "source" => "start", "target" => "set_policy"},
          %{"id" => "e2", "source" => "set_policy", "target" => "end"}
        ]
      }
    end

    def attrs, do: %{Current.attrs() | version: version(), graph: graph()}
  end

  @name "platform.set_script_policy"
  @kill_platform "platform.tenant_script_kill_switch.set"

  setup do
    tenants = Fixture.three_tenants!()
    Fixture.pin!(tenants.p.tenant_id)
    admin = Fx.user!(tenants.p.schema_name, "t3024-activator")
    Fx.platform_admin!(tenants.p.schema_name, admin)

    original_oidc = Application.fetch_env!(:letflow, :oidc)

    Application.put_env(
      :letflow,
      :oidc,
      Keyword.put(original_oidc, :token_verifier, ConfigurableTokenVerifierDouble)
    )

    on_exit(fn -> Application.put_env(:letflow, :oidc, original_oidc) end)

    {:ok, Map.put(tenants, :admin, admin)}
  end

  # Binds `tenant` to a fresh realm, signs one user in (the first request provisions it) and
  # gives it `role`: what a person at the browser holds. Returns the bearer of that session.
  defp session!(tenant, role) do
    realm = Letflow.TenantSlugFixture.unique_realm("t3024")

    {1, _} =
      Repo.update_all(from(t in Tenant, where: t.id == ^tenant.tenant_id),
        set: [idp_realm_id: realm]
      )

    bearer = "realm-token:#{realm}:sub=t3024-#{Ecto.UUID.generate()}"

    first =
      :get
      |> Fixture.api_conn("/api/v1/instances", bearer, tenant.tenant.slug, nil)
      |> Fixture.dispatch_api()

    assert %{credential: :oidc, user_id: user_id} = first.assigns.auth_context
    TokenMintFixture.grant_roles!(tenant.schema_name, user_id, [role])
    bearer
  end

  defp seed!(ctx) do
    {:ok, %{outcome: :created, definition: definition}} =
      Seed.seed(
        prefix: ctx.p.schema_name,
        activator_user_id: ctx.admin.id,
        definition: Definition
      )

    definition
  end

  defp token_start(tenant, roles, variables, name \\ @name),
    do: post_start(tenant, Fixture.mint_token!(tenant, roles), variables, name)

  defp session_start(tenant, role, variables),
    do: post_start(tenant, session!(tenant, role), variables, @name)

  defp post_start(tenant, bearer, variables, name) do
    :post
    |> Fixture.api_conn("/api/v1/instances", bearer, tenant.tenant.slug, %{
      "definition_name" => name,
      "initial_variables" => variables,
      "idempotency_key" => "t3024-#{Ecto.UUID.generate()}"
    })
    |> Fixture.dispatch_api()
  end

  defp variables(target, overrides \\ %{}) do
    Map.merge(
      %{
        "tenant_id" => target.tenant_id,
        "setting" => "kill_switch",
        "value" => true,
        "reason" => "t3024 reason"
      },
      overrides
    )
  end

  defp started_events(prefix) do
    Repo.all(from(e in Event, where: e.event_type == "INSTANCE_STARTED"), prefix: prefix)
  end

  defp policy(tenant), do: Repo.get!(ScriptPolicy, 1, prefix: tenant.schema_name)

  describe "the document" do
    test "G2-1 one platform step, the loosening approval before it, typed variables, TenantsManage" do
      graph = Definition.graph()

      assert Enum.map(graph["nodes"], &{&1["id"], &1["node_type"]}) == [
               {"start", "START"},
               {"loosen_gate", "EXCLUSIVE_GATEWAY"},
               {"request", "HUMAN_TASK"},
               {"approve", "HUMAN_TASK"},
               {"approval_gate", "EXCLUSIVE_GATEWAY"},
               {"set_policy", "SERVICE_TASK"},
               {"end", "END"}
             ]

      # the approver is not the person who confirmed the request, and answers one value only
      approve = Enum.find(graph["nodes"], &(&1["id"] == "approve"))
      assert approve["attributes"]["distinct_from"] == ["request"]
      assert approve["attributes"]["completer_inputs"] == ["approved"]
      assert Map.keys(approve["attributes"]["form_schema"]["properties"]) == ["approved"]

      call =
        graph["nodes"]
        |> Enum.find(&(&1["id"] == "set_policy"))
        |> get_in(["attributes", "platform_call"])

      assert call["function"] == "tenant.set_script_policy"

      assert call["args"] == %{
               "tenant_id" => %{"var" => "tenant_id"},
               "setting" => %{"var" => "setting"},
               "value" => %{"var" => "value"},
               "reason" => %{"var" => "reason"}
             }

      assert call["reads"] == %{
               "tenant_id" => "string",
               "setting" => "string",
               "value" => "boolean",
               "reason" => "string"
             }

      assert call["writes"] == %{
               "kill_switch_on" => "string",
               "solo_audited_allowed" => "string"
             }

      assert Definition.start_permission() == "TenantsManage"

      assert Enum.map(Definition.variable_schemas(), & &1.variable_key) ==
               ~w(tenant_id setting value reason approved kill_switch_on solo_audited_allowed)
    end
  end

  describe "the seed and the activation fence" do
    test "G2-2 created and ACTIVE through the fence, a second seed writes nothing", ctx do
      definition = seed!(ctx)
      assert definition.name == @name
      assert definition.status == :active
      assert definition.graph == Definition.graph()
      assert definition.start_permission == "TenantsManage"

      assert {:ok, %{outcome: :already_present}} =
               Seed.seed(
                 prefix: ctx.p.schema_name,
                 activator_user_id: ctx.admin.id,
                 definition: Definition
               )
    end

    test "G3-0 the seed writes version 2 over the version 1 an environment holds", ctx do
      assert {:ok, %{outcome: :created, version: "1"}} =
               Seed.seed(
                 prefix: ctx.p.schema_name,
                 activator_user_id: ctx.admin.id,
                 definition: V1
               )

      assert {:ok, %{outcome: :created, version: "2"}} =
               Seed.seed(
                 prefix: ctx.p.schema_name,
                 activator_user_id: ctx.admin.id,
                 definition: Definition
               )

      assert {:ok, %{version: "2"}} =
               Definitions.get_active_by_name(@name, prefix: ctx.p.schema_name)
    end

    test "G2-3 an activator without TenantsManage is refused and nothing is written", ctx do
      plain = Fx.user!(ctx.p.schema_name, "t3024-plain")

      assert {:error, :activator_not_permitted} =
               Seed.seed(
                 prefix: ctx.p.schema_name,
                 activator_user_id: plain.id,
                 definition: Definition
               )

      assert {:error, :not_found} =
               Definitions.get_active_by_name(@name, prefix: ctx.p.schema_name)
    end

    test "G2-4 a company tenant cannot seed the definition", ctx do
      assert {:error, :not_the_platform_tenant} =
               Seed.seed(prefix: ctx.a.schema_name, definition: Definition)
    end

    test "G2-5 an activation without an activator is refused by the fence", ctx do
      {:ok, draft} =
        Definitions.create_with_variable_schemas(
          Map.put(Definition.attrs(), :created_by, ctx.admin.id),
          Definition.variable_schemas(),
          prefix: ctx.p.schema_name
        )

      assert {:error, _refused} = Definitions.activate(draft.id, prefix: ctx.p.schema_name)

      assert Repo.get!(ProcessDefinition, draft.id, prefix: ctx.p.schema_name).status == :draft
    end

    test "G2-6 the boot seed switches it on next to the other platform processes", ctx do
      assert {:ok, :created} = BootSeed.run(force: true)

      for name <- ["platform.register_tenant", "platform.tenant_lifecycle", @name] do
        assert {:ok, _active} = Definitions.get_active_by_name(name, prefix: ctx.p.schema_name)
      end

      assert {:ok, :already_present} = BootSeed.run(force: true)

      assert [_one] =
               Repo.all(from(d in ProcessDefinition, where: d.name == @name),
                 prefix: ctx.p.schema_name
               )
    end
  end

  describe "who may start" do
    test "G2-7 a company user cannot start it: 404, no instance, no policy change", ctx do
      seed!(ctx)

      # a company administrator: the definition is unknown in the company's own tenant
      conn = session_start(ctx.a, "TENANT_ADMIN", variables(ctx.b))
      assert conn.status == 404, conn.resp_body

      # a (legacy) PLATFORM_ADMIN token of a company tenant carries no authority there
      conn = token_start(ctx.a, ["PLATFORM_ADMIN"], variables(ctx.b))
      assert conn.status == 403, conn.resp_body

      assert started_events(ctx.a.schema_name) == []
      assert started_events(ctx.p.schema_name) == []
      refute policy(ctx.b).platform_kill_switch
    end

    test "G2-8 a platform-tenant user without TenantsManage cannot start it", ctx do
      seed!(ctx)
      conn = session_start(ctx.p, "TENANT_ADMIN", variables(ctx.a))
      assert conn.status == 404, conn.resp_body
      assert started_events(ctx.p.schema_name) == []
    end

    test "G2-9 a signed-in platform administrator starts it; the step sets the target only",
         ctx do
      seed!(ctx)
      conn = session_start(ctx.p, "PLATFORM_ADMIN", variables(ctx.a))
      assert conn.status == 201, conn.resp_body
      instance_id = Jason.decode!(conn.resp_body)["instance_id"]

      PlatformStepRunner.run_due(ctx.p.schema_name)

      projection =
        Repo.get_by!(InstanceProjection, [instance_id: instance_id], prefix: ctx.p.schema_name)

      assert projection.status == :completed
      assert policy(ctx.a).platform_kill_switch
      refute policy(ctx.b).platform_kill_switch

      assert [event] = started_events(ctx.p.schema_name)
      assert [audit] = SP.entries(ctx.p.schema_name, @kill_platform)
      assert audit.actor_id == event.actor_id
      assert audit.resource_id == ctx.a.tenant_id
    end

    test "G2-10 an unknown setting fails the step and writes nothing", ctx do
      seed!(ctx)

      conn =
        session_start(ctx.p, "PLATFORM_ADMIN", variables(ctx.a, %{"setting" => "tenant_latch"}))

      assert conn.status == 201, conn.resp_body
      instance_id = Jason.decode!(conn.resp_body)["instance_id"]

      PlatformStepRunner.run_due(ctx.p.schema_name)

      projection =
        Repo.get_by!(InstanceProjection, [instance_id: instance_id], prefix: ctx.p.schema_name)

      assert projection.status == :error
      refute policy(ctx.a).platform_kill_switch
      assert SP.entries(ctx.p.schema_name, @kill_platform) == []
    end

    test "G2-12 a non-boolean value is a 422, starts nothing and changes nothing", ctx do
      seed!(ctx)
      conn = session_start(ctx.p, "PLATFORM_ADMIN", variables(ctx.a, %{"value" => "yes"}))
      assert conn.status == 422, conn.resp_body
      assert started_events(ctx.p.schema_name) == []
      refute policy(ctx.a).platform_kill_switch
    end

    # The two PUT .../script-policy/* routes refuse an API token; the process must not be a way
    # round that rule. The refusal is the answer of an unknown definition (INV-5).
    test "G2-13 a platform administrator's API token cannot start it", ctx do
      seed!(ctx)
      conn = token_start(ctx.p, ["PLATFORM_ADMIN"], variables(ctx.a))
      assert conn.status == 404, conn.resp_body

      unknown =
        token_start(ctx.p, ["PLATFORM_ADMIN"], variables(ctx.a), "platform.no_such_definition")

      assert unknown.status == 404

      assert Map.delete(Jason.decode!(conn.resp_body), "trace_id") ==
               Map.delete(Jason.decode!(unknown.resp_body), "trace_id")

      assert started_events(ctx.p.schema_name) == []
      refute policy(ctx.a).platform_kill_switch
    end

    test "G2-14 the credential rule holds for a direct start and for a parent of it", ctx do
      definition = seed!(ctx)

      parent = %{
        name: "t3024-parent",
        graph: %{
          "nodes" => [
            %{"id" => "start", "node_type" => "START"},
            %{
              "id" => "child",
              "node_type" => "SUB_PROCESS",
              "attributes" => %{"definition_name" => @name}
            },
            %{"id" => "end", "node_type" => "END"}
          ],
          "edges" => [
            %{"id" => "e1", "source" => "start", "target" => "child"},
            %{"id" => "e2", "source" => "child", "target" => "end"}
          ]
        }
      }

      session = %{
        user_id: ctx.admin.id,
        tenant_id: ctx.p.tenant_id,
        roles: ["PLATFORM_ADMIN"],
        credential: :oidc
      }

      for {subject, children} <- [{definition, []}, {parent, [definition]}] do
        assert :ok = StartPermission.check(subject, session, children)

        # a token, an unknown kind and a context that names no kind: all refused
        for auth <- [
              %{session | credential: :api_token},
              %{session | credential: nil},
              Map.delete(session, :credential)
            ] do
          assert {:error, :not_found} = StartPermission.check(subject, auth, children)
        end
      end
    end
  end

  # T-3504: the call key of `tenant.set_script_policy` is scoped to the instance, so the same
  # change of the same tenant can be asked for again by a new start (on, off, on again).
  describe "the same change asked for again" do
    test "G2-16 a second start with the same target, setting and value runs as its own call",
         ctx do
      seed!(ctx)
      bearer = session!(ctx.p, "PLATFORM_ADMIN")

      first = post_start(ctx.p, bearer, variables(ctx.a), @name)
      assert first.status == 201, first.resp_body
      PlatformStepRunner.run_due(ctx.p.schema_name)
      assert policy(ctx.a).platform_kill_switch

      # somebody switches it off again (the PUT route's write, here directly)
      Repo.update_all(ScriptPolicy, [set: [platform_kill_switch: false]],
        prefix: ctx.a.schema_name
      )

      # the same reason too: the whole argument set is equal to the first start's
      second = post_start(ctx.p, bearer, variables(ctx.a), @name)
      assert second.status == 201, second.resp_body
      second_id = Jason.decode!(second.resp_body)["instance_id"]
      PlatformStepRunner.run_due(ctx.p.schema_name)

      assert Repo.get_by!(InstanceProjection, [instance_id: second_id], prefix: ctx.p.schema_name).status ==
               :completed

      assert policy(ctx.a).platform_kill_switch
      assert length(SP.entries(ctx.p.schema_name, @kill_platform)) == 2

      # another reason for the same target and value is not a key reuse either
      third =
        post_start(ctx.p, bearer, variables(ctx.a, %{"reason" => "t3504 other"}), @name)

      assert third.status == 201, third.resp_body
    end
  end

  describe "a completer cannot change the target" do
    # A later version that puts a human task before the step and lets it write one of the call's
    # arguments is refused at activation, for each argument.
    for key <- ["tenant_id", "setting", "value", "reason"] do
      test "G2-11 a human task that writes #{key} is refused at activation", ctx do
        key = unquote(key)
        graph = Definition.graph()

        task = %{
          "id" => "ask",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{
            "role" => "PLATFORM_ADMIN",
            "form_schema" => %{
              "type" => "object",
              "properties" => %{key => %{"type" => "string"}}
            }
          }
        }

        edges =
          [
            %{"id" => "e0", "source" => "start", "target" => "ask"},
            %{"id" => "e1", "source" => "ask", "target" => "loosen_gate"}
          ] ++ Enum.reject(graph["edges"], &(&1["id"] == "e1"))

        graph = %{graph | "nodes" => graph["nodes"] ++ [task], "edges" => edges}
        attrs = %{Definition.attrs() | graph: graph}

        {:ok, draft} =
          Definitions.create_with_variable_schemas(
            Map.put(attrs, :created_by, ctx.admin.id),
            Definition.variable_schemas(),
            prefix: ctx.p.schema_name
          )

        activator =
          Letflow.Definitions.Activator.from_auth_context(
            %{user_id: ctx.admin.id, roles: ["PLATFORM_ADMIN"]},
            true
          )

        assert {:error, reason} =
                 Definitions.activate(draft.id, prefix: ctx.p.schema_name, activator: activator)

        assert inspect(reason) =~ "platform_call_input_source_refused"

        assert Repo.get!(ProcessDefinition, draft.id, prefix: ctx.p.schema_name).status == :draft
      end
    end

    # A start form's values are typed by whoever completes it, with whatever credential. For a
    # call that asks for an interactive start they are therefore no start source.
    test "G2-15 a start form that writes the arguments is refused at activation", ctx do
      form = %{
        "id" => "form",
        "node_type" => "HUMAN_TASK",
        "attributes" => %{
          "role" => "PLATFORM_ADMIN",
          "assignee_type" => "STARTER",
          "start_form" => true,
          "completer_inputs" => ["value"]
        }
      }

      gate = %{"id" => "gate", "node_type" => "EXCLUSIVE_GATEWAY"}

      edges = [
        %{"id" => "e0", "source" => "start", "target" => "gate"},
        %{
          "id" => "e1",
          "source" => "gate",
          "target" => "set_policy",
          "condition" => "variables.value != null"
        },
        %{"id" => "e1f", "source" => "gate", "target" => "form", "is_default" => true},
        %{"id" => "e1s", "source" => "form", "target" => "set_policy"},
        %{"id" => "e2", "source" => "set_policy", "target" => "end"}
      ]

      graph = Definition.graph()

      # the step alone, so the start form is the only human task
      kept = Enum.filter(graph["nodes"], &(&1["id"] in ["start", "set_policy", "end"]))
      graph = %{graph | "nodes" => kept ++ [gate, form], "edges" => edges}

      {:ok, parsed} = Letflow.Definitions.Graph.from_map(graph)
      # the premise: the graph's own shape does make `form` a start form
      assert Letflow.Definitions.Graph.start_form_node_id(parsed) == "form"

      {:ok, draft} =
        Definitions.create_with_variable_schemas(
          Map.put(%{Definition.attrs() | graph: graph}, :created_by, ctx.admin.id),
          Definition.variable_schemas(),
          prefix: ctx.p.schema_name
        )

      activator =
        Letflow.Definitions.Activator.from_auth_context(
          %{user_id: ctx.admin.id, roles: ["PLATFORM_ADMIN"]},
          true
        )

      assert {:error, reason} =
               Definitions.activate(draft.id, prefix: ctx.p.schema_name, activator: activator)

      assert inspect(reason) =~ "platform_call_input_source_refused"
      assert Repo.get!(ProcessDefinition, draft.id, prefix: ctx.p.schema_name).status == :draft
    end
  end
end

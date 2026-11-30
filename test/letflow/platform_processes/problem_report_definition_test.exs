defmodule Letflow.PlatformProcesses.ProblemReportDefinitionTest do
  @moduledoc """
  The definition `platform.handle_problem_report`, its seed, its start permission and its
  template (T-3027, BP-PLATFORM-12 G2; the design record `docs/design-bp-platform-12.md`
  sections 2, 4, 5, 6 and 10). Start requests go through the real router with an interactive
  (OIDC) session; the platform step runner is run by hand (the poller is off in the test
  environment). The OIDC verifier is the suite's configurable double.

  `async: false`: the platform tenant pin and the verifier setting are VM-global.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.PlatformCalls
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Definitions.StepMapping
  alias Letflow.Engine.PlatformStepRunner
  alias Letflow.Engine.Task
  alias Letflow.EventStore.Event
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Identity.Tenant
  alias Letflow.NotificationTemplates
  alias Letflow.NotificationTemplates.Registry
  alias Letflow.Oidc.ConfigurableTokenVerifierDouble
  alias Letflow.OutboundDestinations
  alias Letflow.PlatformProcesses.BootSeed
  alias Letflow.PlatformProcesses.ProblemReportDefinition, as: Definition
  alias Letflow.PlatformProcesses.Seed
  alias Letflow.ProblemReports.Report
  alias Letflow.Repo
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: Fixture
  alias Letflow.Support.TokenMintFixture

  @name "platform.handle_problem_report"
  @template_key "problem_report_handled"

  setup do
    tenants = Fixture.three_tenants!()
    Fixture.pin!(tenants.p.tenant_id)
    admin = Fx.user!(tenants.p.schema_name, "t3027-activator")
    Fx.platform_admin!(tenants.p.schema_name, admin)

    # The mail channel of the platform tenant is open, the way the seed opens it before it
    # switches a version with a notification step on (G14): a version that cannot send
    # anything is never switched on.
    {:ok, _channels} =
      OutboundDestinations.open_channels(
        tenants.p.schema_name,
        admin.id,
        Definition.graph()
      )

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
    realm = Letflow.TenantSlugFixture.unique_realm("t3027")

    {1, _} =
      Repo.update_all(from(t in Tenant, where: t.id == ^tenant.tenant_id),
        set: [idp_realm_id: realm]
      )

    bearer = "realm-token:#{realm}:sub=t3027-#{Ecto.UUID.generate()}"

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

  defp session_start(tenant, role, variables) do
    post_start(tenant, session!(tenant, role), variables)
  end

  defp post_start(tenant, bearer, variables) do
    :post
    |> Fixture.api_conn("/api/v1/instances", bearer, tenant.tenant.slug, %{
      "definition_name" => @name,
      "initial_variables" => variables,
      "idempotency_key" => "t3027-#{Ecto.UUID.generate()}"
    })
    |> Fixture.dispatch_api()
  end

  defp variables(report_id, overrides \\ %{}) do
    Map.merge(
      %{
        "report_id" => report_id,
        "notify_email" => "owner@t3027.example.com"
      },
      overrides
    )
  end

  # A report a company sent, in the platform tenant's schema (where the inbox reads it).
  defp report!(ctx, attrs \\ %{}) do
    %Report{}
    |> Ecto.Changeset.change(
      Map.merge(
        %{
          tenant_id: ctx.p.tenant_id,
          reporter_tenant_id: ctx.a.tenant_id,
          reporter_user_id: Ecto.UUID.generate(),
          reporter_name: "Reporter",
          text: "The purchase date is not retained after commissioning",
          context: %{},
          consented_at: DateTime.utc_now(),
          class: "problem",
          status: "received"
        },
        attrs
      )
    )
    |> Repo.insert!(prefix: ctx.p.schema_name)
  end

  defp started_events(prefix) do
    Repo.all(from(e in Event, where: e.event_type == "INSTANCE_STARTED"), prefix: prefix)
  end

  defp open_task(prefix, instance_id) do
    Repo.one!(
      from(t in Task, where: t.instance_id == ^instance_id and t.status == :pending),
      prefix: prefix
    )
  end

  describe "the document" do
    test "G2-1 the graph, the typed context and the start permission" do
      graph = Definition.graph()

      assert Enum.map(graph["nodes"], & &1["id"]) ==
               ["start", "read_report", "handle", "confirm_closed", "notify", "end"]

      assert Enum.map(graph["nodes"], & &1["node_type"]) ==
               ["START", "SERVICE_TASK", "HUMAN_TASK", "SERVICE_TASK", "SERVICE_TASK", "END"]

      read = graph["nodes"] |> Enum.at(1) |> get_in(["attributes", "platform_call"])

      assert read["function"] == "problem_report.read"
      assert read["args"] == %{"report_id" => %{"var" => "report_id"}}
      assert read["reads"] == %{"report_id" => "string"}
      assert read["writes"] == %{"report_status" => "string", "report_number" => "string"}

      closed = graph["nodes"] |> Enum.at(3) |> get_in(["attributes", "platform_call"])

      assert closed["function"] == "problem_report.require_closed"
      assert closed["args"] == %{"report_id" => %{"var" => "report_id"}}
      assert closed["reads"] == %{"report_id" => "string"}
      assert closed["writes"] == %{}

      notify = graph["nodes"] |> Enum.at(4) |> get_in(["attributes", "notify"])

      assert notify["template_key"] == @template_key
      assert notify["recipient"] == %{"var" => "notify_email"}

      assert notify["values"] == %{
               "report_number" => %{"var" => "report_number"},
               "report_status" => %{"var" => "report_status"}
             }

      assert Definition.start_permission() == "ProblemReportsManage"

      assert Enum.map(Definition.variable_schemas(), & &1.variable_key) ==
               ~w(report_id notify_email report_status report_number comment)
    end

    test "G2-2 the human task is addressed by ROLE only" do
      task = Definition.graph()["nodes"] |> Enum.at(2)

      assert task["attributes"]["role"] == "PLATFORM_ADMIN"
      refute Map.has_key?(task["attributes"], "required_permission")

      # The reason the task names no permission: the only atom that fits is PLATFORM scope and
      # the graph check refuses that on a HUMAN_TASK (the design record's open decision D3).
      graph = Definition.graph()

      with_permission = %{
        graph
        | "nodes" =>
            List.replace_at(graph["nodes"], 2, %{
              task
              | "attributes" =>
                  Map.put(task["attributes"], "required_permission", "ProblemReportsManage")
            })
      }

      {:ok, parsed} = Graph.from_map(with_permission)
      violations = Graph.validate_node_attributes(parsed).violations

      assert Enum.any?(violations, &(&1.code == :invalid_required_permission))
    end
  end

  describe "the seed and the activation fence" do
    test "G2-3 created and ACTIVE through the fence, a second seed writes nothing", ctx do
      definition = seed!(ctx)

      assert definition.name == @name
      assert definition.status == :active
      assert definition.graph == Definition.graph()
      assert definition.start_permission == "ProblemReportsManage"

      assert {:ok, %{outcome: :already_present}} =
               Seed.seed(
                 prefix: ctx.p.schema_name,
                 activator_user_id: ctx.admin.id,
                 definition: Definition
               )
    end

    test "G2-4 a NEWER active version is kept and nothing is written", ctx do
      {:ok, draft} =
        Definitions.create_with_variable_schemas(
          Map.put(%{Definition.attrs() | version: "2"}, :created_by, ctx.admin.id),
          Definition.variable_schemas(),
          prefix: ctx.p.schema_name
        )

      {:ok, %{definition: v2}} =
        Definitions.activate(draft.id, prefix: ctx.p.schema_name, activator: activator(ctx))

      assert v2.version == "2"

      assert {:ok, %{outcome: :newer_version_kept, version: "2"}} =
               Seed.seed(
                 prefix: ctx.p.schema_name,
                 activator_user_id: ctx.admin.id,
                 definition: Definition
               )

      # the newer version is the one that runs, and the seed's own version was never written
      assert {:ok, active} = Definitions.get_active_by_name(@name, prefix: ctx.p.schema_name)
      assert active.version == "2"

      assert Repo.all(from(d in ProcessDefinition, where: d.version == "1"),
               prefix: ctx.p.schema_name
             ) == []
    end

    test "G2-5 an activator without the catalogue atom is refused and nothing is written", ctx do
      plain = Fx.user!(ctx.p.schema_name, "t3027-plain")

      assert {:error, :activator_not_permitted} =
               Seed.seed(
                 prefix: ctx.p.schema_name,
                 activator_user_id: plain.id,
                 definition: Definition
               )

      assert {:error, :not_found} =
               Definitions.get_active_by_name(@name, prefix: ctx.p.schema_name)
    end

    test "G2-6 a company tenant cannot seed the definition", ctx do
      assert {:error, :not_the_platform_tenant} =
               Seed.seed(prefix: ctx.a.schema_name, definition: Definition)
    end

    test "G2-7 the boot seed switches it on next to the other platform processes", ctx do
      assert {:ok, :created} = BootSeed.run(force: true)

      for name <- [
            "platform.register_tenant",
            "platform.tenant_lifecycle",
            "platform.set_script_policy",
            @name
          ] do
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
    test "G2-8 a company administrator cannot start it: the unknown-definition answer", ctx do
      seed!(ctx)
      report = report!(ctx)

      conn = session_start(ctx.a, "TENANT_ADMIN", variables(report.id))

      assert conn.status == 404, conn.resp_body
      assert started_events(ctx.a.schema_name) == []
      assert started_events(ctx.p.schema_name) == []
    end

    test "G2-9 a platform-tenant user without the atom cannot start it", ctx do
      seed!(ctx)
      report = report!(ctx)

      conn = session_start(ctx.p, "TENANT_ADMIN", variables(report.id))

      assert conn.status == 404, conn.resp_body
      assert started_events(ctx.p.schema_name) == []
    end

    test "G2-10 a signed-in platform administrator starts it and the instance waits at the task",
         ctx do
      seed!(ctx)
      report = report!(ctx)

      conn = session_start(ctx.p, "PLATFORM_ADMIN", variables(report.id))
      assert conn.status == 201, conn.resp_body

      instance_id = Jason.decode!(conn.resp_body)["instance_id"]

      # the read step runs and answers the status and the number of the report
      PlatformStepRunner.run_due(ctx.p.schema_name)

      projection =
        Repo.get_by!(InstanceProjection, [instance_id: instance_id], prefix: ctx.p.schema_name)

      assert projection.status == :active
      assert projection.variables["report_status"] == "received"
      assert projection.variables["report_number"] == "SR-" <> Integer.to_string(report.seq)

      # the owner's own task is open, addressed to the ROLE
      task = open_task(ctx.p.schema_name, instance_id)
      assert task.node_id == "handle"
      assert task.assignee_type == "ROLE"
      assert task.assignee_ref == "PLATFORM_ADMIN"
    end

    test "G2-11 the closing check refuses an open report and the instance goes to ERROR", ctx do
      seed!(ctx)
      report = report!(ctx)

      conn = session_start(ctx.p, "PLATFORM_ADMIN", variables(report.id))
      assert conn.status == 201, conn.resp_body
      instance_id = Jason.decode!(conn.resp_body)["instance_id"]

      PlatformStepRunner.run_due(ctx.p.schema_name)

      task = open_task(ctx.p.schema_name, instance_id)

      # the owner's own words: the task carries no write the platform steps read
      assert {:ok, _result} =
               Letflow.Engine.complete_task(
                 task.id,
                 %{
                   actor_id: ctx.admin.id,
                   output_variables: %{"comment" => "handled"},
                   idempotency_key: "t3027-complete-#{Ecto.UUID.generate()}"
                 },
                 prefix: ctx.p.schema_name
               )

      PlatformStepRunner.run_due(ctx.p.schema_name)

      projection =
        Repo.get_by!(InstanceProjection, [instance_id: instance_id], prefix: ctx.p.schema_name)

      assert projection.status == :error
      assert inspect(projection.error_detail) =~ "platform_call_report_not_closed"
    end
  end

  describe "the typed context" do
    test "G2-12 a start whose report id is not a string starts nothing", ctx do
      seed!(ctx)

      conn = session_start(ctx.p, "PLATFORM_ADMIN", variables(42))

      assert conn.status == 422, conn.resp_body
      assert started_events(ctx.p.schema_name) == []
    end

    test "G2-13 no platform step reads what the completer may write", _ctx do
      {:ok, graph} = Graph.from_map(Definition.graph())

      writable = StepMapping.completer_writable_keys(graph.nodes)

      assert writable == MapSet.new(["comment"])

      # no catalogue step and no notification step reads a variable of the completer
      assert Enum.all?(PlatformCalls.read_keys(graph.nodes), &(not MapSet.member?(writable, &1)))

      assert Enum.all?(
               Letflow.Definitions.NotifyCalls.read_keys(graph.nodes),
               &(not MapSet.member?(writable, &1))
             )

      # and the steps read the report from the START only
      assert PlatformCalls.read_keys(graph.nodes) == ["report_id"]
    end

    test "G2-14 a forged report id in the task result is refused", ctx do
      seed!(ctx)
      report = report!(ctx)

      conn = session_start(ctx.p, "PLATFORM_ADMIN", variables(report.id))
      assert conn.status == 201, conn.resp_body
      instance_id = Jason.decode!(conn.resp_body)["instance_id"]

      PlatformStepRunner.run_due(ctx.p.schema_name)

      task = open_task(ctx.p.schema_name, instance_id)

      assert {:error, {:output_refused, %{missing_keys: [], rejected_keys: refused}}} =
               Letflow.Engine.complete_task(
                 task.id,
                 %{
                   actor_id: ctx.admin.id,
                   output_variables: %{"report_id" => Ecto.UUID.generate()},
                   idempotency_key: "t3027-forged-#{Ecto.UUID.generate()}"
                 },
                 prefix: ctx.p.schema_name
               )

      assert "report_id" in refused
    end
  end

  describe "the template" do
    test "G2-15 the key is registered with its allow-list and its three locales" do
      assert @template_key in Registry.keys()
      assert Registry.placeholders(@template_key) == ~w(report_number report_status)

      for locale <- ~w(en ru kk) do
        assert {:ok, _} =
                 NotificationTemplates.validate_subject(
                   @template_key,
                   Registry.default(@template_key, :subject, locale)
                 )

        assert {:ok, _} =
                 NotificationTemplates.validate_body(
                   @template_key,
                   Registry.default(@template_key, :body, locale)
                 )
      end

      # the Russian and the Kazakh text are the platform's own, not the English one
      refute Registry.default(@template_key, :subject, "ru") ==
               Registry.default(@template_key, :subject)

      refute Registry.default(@template_key, :body, "kk") ==
               Registry.default(@template_key, :body)

      # a locale the key does not translate falls back to the default
      assert Registry.default(@template_key, :subject, "de") ==
               Registry.default(@template_key, :subject)
    end

    test "G2-16 the preview renders the text of the locale it is given", ctx do
      for locale <- ~w(en ru kk) do
        assert {:ok, %{subject: subject, body: body, source: :default}} =
                 NotificationTemplates.preview(
                   ctx.p.schema_name,
                   @template_key,
                   locale,
                   nil,
                   nil,
                   %{"report_number" => "SR-1", "report_status" => "answered"}
                 )

        assert subject =~ "SR-1"
        assert body =~ "answered"
      end
    end
  end

  defp activator(ctx) do
    Activator.from_auth_context(%{user_id: ctx.admin.id, roles: ["PLATFORM_ADMIN"]}, true)
  end
end

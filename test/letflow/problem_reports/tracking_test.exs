defmodule Letflow.ProblemReports.TrackingTest do
  @moduledoc """
  The BINDING between a problem report and the tracking instance of
  `platform.handle_problem_report` (T-3028, BP-PLATFORM-12 G3; the design record
  `docs/design-bp-platform-12.md` sections 2, 4 and 10).

  The requests go through the real router with an interactive (OIDC) session; the platform
  step runner is run by hand (the poller is off in the test environment). The OIDC verifier
  is the suite's configurable double.

  `async: false`: the platform tenant pin and the verifier setting are VM-global.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine.PlatformStepRunner
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Identity.Tenant
  alias Letflow.Oidc.ConfigurableTokenVerifierDouble
  alias Letflow.OutboundDestinations
  alias Letflow.PlatformProcesses.ProblemReportDefinition, as: Definition
  alias Letflow.PlatformProcesses.Seed
  alias Letflow.ProblemReports.Report
  alias Letflow.Repo
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: Fixture
  alias Letflow.Support.TokenMintFixture

  setup do
    tenants = Fixture.three_tenants!()
    Fixture.pin!(tenants.p.tenant_id)
    admin = Fx.user!(tenants.p.schema_name, "t3028-activator")
    Fx.platform_admin!(tenants.p.schema_name, admin)

    original_oidc = Application.fetch_env!(:letflow, :oidc)

    Application.put_env(
      :letflow,
      :oidc,
      Keyword.put(original_oidc, :token_verifier, ConfigurableTokenVerifierDouble)
    )

    on_exit(fn -> Application.put_env(:letflow, :oidc, original_oidc) end)

    ctx = Map.put(tenants, :admin, admin)

    # The mail channel of the platform tenant is open, the way the seed opens it before it
    # switches a version with a notification step on (G14): a version that cannot send
    # anything is never switched on.
    {:ok, _channels} =
      OutboundDestinations.open_channels(
        ctx.p.schema_name,
        admin.id,
        Definition.graph()
      )

    {:ok, %{outcome: :created}} =
      Seed.seed(
        prefix: ctx.p.schema_name,
        activator_user_id: ctx.admin.id,
        definition: Definition
      )

    {:ok, ctx}
  end

  describe "the owner starts the tracking of a report" do
    test "T3-1 the start answers the instance and the inbox row shows it", ctx do
      report = report!(ctx)

      bearer = session!(ctx.p, "PLATFORM_ADMIN")
      conn = post_tracking(ctx.p, bearer, report.id)
      assert conn.status == 202, conn.resp_body

      body = Jason.decode!(conn.resp_body)
      assert body["status"] == "ACTIVE"
      assert body["replayed"] == nil
      instance_id = body["instance_id"]

      projection =
        Repo.get_by!(InstanceProjection, [instance_id: instance_id], prefix: ctx.p.schema_name)

      assert projection.status == :active
      # The join key of the binding: the report's own id, prefixed.
      assert projection.correlation_key == "problem-report:" <> report.id

      # The read step runs and the owner's own task opens.
      PlatformStepRunner.run_due(ctx.p.schema_name)

      list = inbox_list(ctx.p, bearer)
      assert list.status == 200, list.resp_body

      row =
        list.resp_body
        |> Jason.decode!()
        |> Map.fetch!("reports")
        |> Enum.find(&(&1["id"] == report.id))

      assert row["tracking"]["instance_id"] == instance_id
      assert row["tracking"]["status"] == "ACTIVE"
      assert row["tracking"]["task"]["node_id"] == "handle"
      assert row["tracking"]["task"]["status"] == "PENDING"
    end

    test "T3-2 a second click answers the FIRST instance, not a second one", ctx do
      report = report!(ctx)

      bearer = session!(ctx.p, "PLATFORM_ADMIN")
      first = post_tracking(ctx.p, bearer, report.id)
      assert first.status == 202, first.resp_body
      first_body = Jason.decode!(first.resp_body)

      second = post_tracking(ctx.p, bearer, report.id)
      assert second.status == 202, second.resp_body
      second_body = Jason.decode!(second.resp_body)

      assert second_body["instance_id"] == first_body["instance_id"]
      assert second_body["replayed"] == true

      instances =
        Repo.all(
          from(p in InstanceProjection,
            where: p.correlation_key == ^("problem-report:" <> report.id)
          ),
          prefix: ctx.p.schema_name
        )

      assert length(instances) == 1
    end

    test "T3-3 a report nobody tracked carries no tracking", ctx do
      report = report!(ctx)
      bearer = session!(ctx.p, "PLATFORM_ADMIN")

      list = inbox_list(ctx.p, bearer)
      assert list.status == 200, list.resp_body

      row =
        list.resp_body
        |> Jason.decode!()
        |> Map.fetch!("reports")
        |> Enum.find(&(&1["id"] == report.id))

      assert row["tracking"] == nil
    end
  end

  describe "who may start" do
    test "T3-4 a platform user without the atom is refused and nothing is written", ctx do
      report = report!(ctx)

      conn = post_tracking(ctx.p, session!(ctx.p, "TENANT_ADMIN"), report.id)

      assert conn.status == 403, conn.resp_body

      assert Repo.all(from(p in InstanceProjection, select: p.instance_id),
               prefix: ctx.p.schema_name
             ) == []
    end

    test "T3-5 a company tenant cannot start it", ctx do
      report = report!(ctx)

      conn = post_tracking(ctx.a, session!(ctx.a, "TENANT_ADMIN"), report.id)

      assert conn.status == 403, conn.resp_body

      assert Repo.all(from(p in InstanceProjection, select: p.instance_id),
               prefix: ctx.p.schema_name
             ) == []
    end
  end

  describe "the refusals" do
    test "T3-6 a malformed report id answers not found and starts nothing", ctx do
      conn = post_tracking(ctx.p, session!(ctx.p, "PLATFORM_ADMIN"), "not-a-uuid")

      assert conn.status == 404, conn.resp_body

      assert Repo.all(from(p in InstanceProjection, select: p.instance_id),
               prefix: ctx.p.schema_name
             ) == []
    end

    test "T3-7 an id longer than a uuid answers not found and starts nothing", ctx do
      conn = post_tracking(ctx.p, session!(ctx.p, "PLATFORM_ADMIN"), String.duplicate("a", 4_096))

      assert conn.status == 404, conn.resp_body

      assert Repo.all(from(p in InstanceProjection, select: p.instance_id),
               prefix: ctx.p.schema_name
             ) == []
    end

    test "T3-8 a definition that needs reactivation answers conflict and starts nothing", ctx do
      report = report!(ctx)

      definition =
        Repo.get_by!(ProcessDefinition, [name: "platform.handle_problem_report"],
          prefix: ctx.p.schema_name
        )

      {1, nil} =
        Repo.update_all(
          from(d in ProcessDefinition, where: d.id == ^definition.id),
          [
            set: [
              needs_reactivation_at: DateTime.utc_now(),
              needs_reactivation_reason: "the activator lost the authority"
            ]
          ],
          prefix: ctx.p.schema_name
        )

      conn = post_tracking(ctx.p, session!(ctx.p, "PLATFORM_ADMIN"), report.id)

      # The generic start route's own answer for a definition that needs reactivation
      # (`Letflow.Routers.Instances`): a 409, never a 5xx (INV-8, the G-01 probe's M7 rule).
      assert conn.status == 409, conn.resp_body
      assert Jason.decode!(conn.resp_body)["error"] == "definition_needs_reactivation"

      assert Repo.all(from(p in InstanceProjection, select: p.instance_id),
               prefix: ctx.p.schema_name
             ) == []
    end
  end

  # ── helpers ───────────────────────────────────────────────────────────────

  defp post_tracking(tenant, bearer, report_id) do
    :post
    |> Fixture.api_conn(
      "/api/v1/platform-problem-reports/#{report_id}/tracking",
      bearer,
      tenant.tenant.slug,
      %{}
    )
    |> Fixture.dispatch_api()
  end

  defp inbox_list(tenant, bearer) do
    :get
    |> Fixture.api_conn(
      "/api/v1/platform-problem-reports",
      bearer,
      tenant.tenant.slug,
      nil
    )
    |> Fixture.dispatch_api()
  end

  # Binds `tenant` to a fresh realm, signs one user in (the first request provisions it) and
  # gives it `role`: what a person at the browser holds.
  defp session!(tenant, role) do
    realm = Letflow.TenantSlugFixture.unique_realm("t3028")

    {1, _} =
      Repo.update_all(from(t in Tenant, where: t.id == ^tenant.tenant_id),
        set: [idp_realm_id: realm]
      )

    bearer = "realm-token:#{realm}:sub=t3028-#{Ecto.UUID.generate()}"

    first =
      :get
      |> Fixture.api_conn("/api/v1/instances", bearer, tenant.tenant.slug, nil)
      |> Fixture.dispatch_api()

    assert %{credential: :oidc, user_id: user_id} = first.assigns.auth_context
    TokenMintFixture.grant_roles!(tenant.schema_name, user_id, [role])
    bearer
  end

  # A report a company sent, in the platform tenant's schema (where the inbox reads it).
  defp report!(ctx) do
    %Report{}
    |> Ecto.Changeset.change(%{
      tenant_id: ctx.p.tenant_id,
      reporter_tenant_id: ctx.a.tenant_id,
      reporter_user_id: Ecto.UUID.generate(),
      reporter_name: "Reporter",
      text: "The purchase date is not retained after commissioning",
      context: %{},
      consented_at: DateTime.utc_now(),
      class: "problem",
      status: "received"
    })
    |> Repo.insert!(prefix: ctx.p.schema_name)
  end
end

defmodule Letflow.PlatformProcesses.ScriptPolicyApprovalTest do
  @moduledoc """
  The second-holder approval of a LOOSENING change of `platform.set_script_policy` (T-3025,
  BP-PLATFORM-04 G3; `docs/design-bp-platform-04.md` section 8). Everything goes through the real
  router with interactive (OIDC) sessions or real API tokens; the platform step runner is run by
  hand (the poller is off in the test environment).

  `async: false`: the platform tenant pin and the verifier setting are VM-global.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.ApprovalRules
  alias Letflow.Audit
  alias Letflow.Engine.PlatformStepRunner
  alias Letflow.Engine.Task
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Identity
  alias Letflow.Identity.Tenant
  alias Letflow.Oidc.ConfigurableTokenVerifierDouble
  alias Letflow.PlatformFunctions.Impl.TenantSetScriptPolicy, as: Body
  alias Letflow.PlatformProcesses.ScriptPolicyDefinition, as: Definition
  alias Letflow.PlatformProcesses.Seed
  alias Letflow.Scripts.ScriptPolicy
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: Fixture
  alias Letflow.Support.ScriptPolicyFixture, as: SP
  alias Letflow.Support.TokenMintFixture

  @name "platform.set_script_policy"
  @kill_platform "platform.tenant_script_kill_switch.set"

  setup do
    tenants = Fixture.three_tenants!()
    Fixture.pin!(tenants.p.tenant_id)
    activator = Fx.user!(tenants.p.schema_name, "t3025-activator")
    Fx.platform_admin!(tenants.p.schema_name, activator)

    original_oidc = Application.fetch_env!(:letflow, :oidc)

    Application.put_env(
      :letflow,
      :oidc,
      Keyword.put(original_oidc, :token_verifier, ConfigurableTokenVerifierDouble)
    )

    on_exit(fn -> Application.put_env(:letflow, :oidc, original_oidc) end)

    {:ok, %{outcome: :created}} =
      Seed.seed(
        prefix: tenants.p.schema_name,
        activator_user_id: activator.id,
        definition: Definition
      )

    realm = Letflow.TenantSlugFixture.unique_realm("t3025")

    {1, _} =
      Repo.update_all(from(t in Tenant, where: t.id == ^tenants.p.tenant_id),
        set: [idp_realm_id: realm]
      )

    tenants = Map.put(tenants, :realm, realm)
    starter = session!(tenants)
    second = session!(tenants)

    # The kill switch is ON, so switching it off is a loosening change.
    tighten!(tenants, starter)

    {:ok, Map.merge(tenants, %{starter: starter, second: second})}
  end

  # One platform administrator signed in at the browser.
  defp session!(tenants) do
    bearer = "realm-token:#{tenants.realm}:sub=t3025-#{Ecto.UUID.generate()}"

    first =
      :get
      |> Fixture.api_conn("/api/v1/instances", bearer, tenants.p.tenant.slug, nil)
      |> Fixture.dispatch_api()

    assert %{credential: :oidc, user_id: user_id} = first.assigns.auth_context
    TokenMintFixture.grant_roles!(tenants.p.schema_name, user_id, ["PLATFORM_ADMIN"])
    %{bearer: bearer, user_id: user_id}
  end

  defp request(ctx, method, path, bearer, body) do
    method
    |> Fixture.api_conn("/api/v1" <> path, bearer, ctx.p.tenant.slug, body)
    |> Fixture.dispatch_api()
  end

  defp start!(ctx, who, overrides) do
    variables =
      Map.merge(
        %{
          "tenant_id" => ctx.a.tenant_id,
          "setting" => "kill_switch",
          "value" => false,
          "reason" => "t3025 reason"
        },
        overrides
      )

    conn =
      request(ctx, :post, "/instances", who.bearer, %{
        "definition_name" => @name,
        "initial_variables" => variables,
        "idempotency_key" => "t3025-#{Ecto.UUID.generate()}"
      })

    assert conn.status == 201, conn.resp_body
    Jason.decode!(conn.resp_body)["instance_id"]
  end

  defp tighten!(ctx, who) do
    id = start!(ctx, who, %{"value" => true})
    PlatformStepRunner.run_due(ctx.p.schema_name)
    assert status(ctx, id) == :completed
    assert policy(ctx).platform_kill_switch
  end

  defp tasks(ctx, instance_id) do
    Repo.all(from(t in Task, where: t.instance_id == ^instance_id), prefix: ctx.p.schema_name)
  end

  defp pending!(ctx, instance_id, node_id) do
    assert [task] =
             Enum.filter(tasks(ctx, instance_id), &(&1.status == :pending)),
           "expected one pending task"

    assert task.node_id == node_id
    task
  end

  defp complete(ctx, task, bearer, body),
    do: request(ctx, :post, "/tasks/#{task.id}/complete", bearer, body)

  # The starter confirms the request; the approval task is then pending.
  defp to_approval!(ctx, instance_id, who) do
    task = pending!(ctx, instance_id, "request")
    conn = complete(ctx, task, who.bearer, %{})
    assert conn.status == 200, conn.resp_body
    pending!(ctx, instance_id, "approve")
  end

  defp status(ctx, instance_id) do
    Repo.get_by!(InstanceProjection, [instance_id: instance_id], prefix: ctx.p.schema_name).status
  end

  defp policy(ctx), do: Repo.get!(ScriptPolicy, 1, prefix: ctx.a.schema_name)

  defp self_approvals(ctx) do
    Repo.all(from(a in Audit.Entry, where: a.action == "task.self_approved"),
      prefix: ctx.p.schema_name
    )
  end

  # The kill-switch rows of the platform chain; the one of the setup's tightening is the first.
  defp platform_rows(ctx), do: SP.entries(ctx.p.schema_name, @kill_platform)

  describe "which change needs an approval" do
    test "G3-1 tightening runs at once, with no human task", ctx do
      id = start!(ctx, ctx.starter, %{"setting" => "solo_audited", "value" => false})
      assert tasks(ctx, id) == []
      PlatformStepRunner.run_due(ctx.p.schema_name)
      assert status(ctx, id) == :completed
    end

    test "G3-2 loosening waits for the approval: kill switch off and solo_audited allowed", ctx do
      for overrides <- [%{}, %{"setting" => "solo_audited", "value" => true}] do
        id = start!(ctx, ctx.starter, overrides)
        PlatformStepRunner.run_due(ctx.p.schema_name)
        assert status(ctx, id) == :active
        pending!(ctx, id, "request")
      end

      assert policy(ctx).platform_kill_switch
      refute policy(ctx).platform_solo_audited_allowed
    end
  end

  describe "the second holder" do
    test "G3-3 the starter cannot approve; a second platform administrator can", ctx do
      id = start!(ctx, ctx.starter, %{})
      approve = to_approval!(ctx, id, ctx.starter)

      refused = complete(ctx, approve, ctx.starter.bearer, %{"approved" => true})
      assert refused.status in [403, 409, 422], refused.resp_body
      assert refused.resp_body =~ "separation"
      assert pending!(ctx, id, "approve")

      ok = complete(ctx, approve, ctx.second.bearer, %{"approved" => true})
      assert ok.status == 200, ok.resp_body
      PlatformStepRunner.run_due(ctx.p.schema_name)

      assert status(ctx, id) == :completed
      refute policy(ctx).platform_kill_switch
      assert [_tighten, loosen] = platform_rows(ctx)
      assert loosen.actor_id == ctx.starter.user_id
      assert self_approvals(ctx) == []
    end

    test "G3-4 a rejection ends the instance and changes nothing", ctx do
      id = start!(ctx, ctx.starter, %{})
      approve = to_approval!(ctx, id, ctx.starter)

      conn = complete(ctx, approve, ctx.second.bearer, %{"approved" => false})
      assert conn.status == 200, conn.resp_body
      PlatformStepRunner.run_due(ctx.p.schema_name)

      assert status(ctx, id) == :completed
      assert policy(ctx).platform_kill_switch
      assert [_tighten] = platform_rows(ctx)
    end

    test "G3-5 an approval with no answer is refused", ctx do
      id = start!(ctx, ctx.starter, %{})
      approve = to_approval!(ctx, id, ctx.starter)

      conn = complete(ctx, approve, ctx.second.bearer, %{})
      assert conn.status == 422, conn.resp_body
      assert pending!(ctx, id, "approve")
    end

    test "G3-6 neither task can change the target, setting, value or reason", ctx do
      id = start!(ctx, ctx.starter, %{})
      first = pending!(ctx, id, "request")

      for {key, value} <- [
            {"tenant_id", ctx.b.tenant_id},
            {"setting", "solo_audited"},
            {"value", true},
            {"reason", "another"}
          ] do
        conn = complete(ctx, first, ctx.starter.bearer, %{key => value})
        assert conn.status == 422, "request #{key}: #{conn.resp_body}"
      end

      approve = to_approval!(ctx, id, ctx.starter)

      conn =
        complete(ctx, approve, ctx.second.bearer, %{
          "approved" => true,
          "tenant_id" => ctx.b.tenant_id
        })

      assert conn.status == 422, conn.resp_body
      assert pending!(ctx, id, "approve")
    end

    test "G3-7 a second person's request confirmation does not let the starter approve alone",
         ctx do
      id = start!(ctx, ctx.starter, %{})
      approve = to_approval!(ctx, id, ctx.second)

      # the engine's pair rule compares with the request task only, so it lets this through ...
      conn = complete(ctx, approve, ctx.starter.bearer, %{"approved" => true})
      assert conn.status == 200, conn.resp_body
      PlatformStepRunner.run_due(ctx.p.schema_name)

      # ... and the step refuses it: the starter approved their own change with the switch ON
      assert status(ctx, id) == :error
      assert policy(ctx).platform_kill_switch
      assert [_tighten] = platform_rows(ctx)
    end

    test "G3-8 an API token cannot approve, not even a second administrator's own", ctx do
      id = start!(ctx, ctx.starter, %{})
      approve = to_approval!(ctx, id, ctx.starter)

      {:ok, %{plaintext: token}} =
        Identity.create_token(
          ctx.second.user_id,
          %{roles: ["PLATFORM_ADMIN"], expires_at: nil},
          prefix: ctx.p.schema_name
        )

      conn = complete(ctx, approve, token, %{"approved" => true})
      assert conn.status == 404, conn.resp_body
      assert pending!(ctx, id, "approve")
      assert policy(ctx).platform_kill_switch
    end

    test "G3-9 a company tenant's user cannot see or complete the task", ctx do
      id = start!(ctx, ctx.starter, %{})
      approve = to_approval!(ctx, id, ctx.starter)

      token = Fixture.mint_token!(ctx.a, ["TENANT_ADMIN"])

      conn =
        :post
        |> Fixture.api_conn(
          "/api/v1/tasks/#{approve.id}/complete",
          token,
          ctx.a.tenant.slug,
          %{"approved" => true}
        )
        |> Fixture.dispatch_api()

      assert conn.status == 404, conn.resp_body
      assert pending!(ctx, id, "approve")
    end
  end

  describe "the switch (solo administrator)" do
    setup ctx do
      assert [item] =
               Enum.filter(
                 ApprovalRules.list(ctx.p.schema_name),
                 &(&1.definition_name == @name)
               )

      assert item.node_id == "approve" and item.four_eyes

      {:ok, _item} =
        ApprovalRules.put(
          ctx.p.schema_name,
          @name,
          "approve",
          %{"four_eyes" => false, "reason" => "one platform administrator"},
          %{user_id: ctx.starter.user_id, trace_id: nil}
        )

      :ok
    end

    test "G3-10 the starter approves their own change and the audit says so", ctx do
      id = start!(ctx, ctx.starter, %{})
      approve = to_approval!(ctx, id, ctx.starter)

      conn = complete(ctx, approve, ctx.starter.bearer, %{"approved" => true})
      assert conn.status == 200, conn.resp_body
      PlatformStepRunner.run_due(ctx.p.schema_name)

      assert status(ctx, id) == :completed
      refute policy(ctx).platform_kill_switch

      assert [row] = self_approvals(ctx)
      assert row.actor_id == ctx.starter.user_id
      assert row.resource_id == approve.id
      assert row.after_state["definition_name"] == @name
      assert row.after_state["node_id"] == "approve"
    end
  end

  describe "the step body checks the approval itself" do
    test "G3-11 a loosening call with no approval in the instance is refused", ctx do
      id = start!(ctx, ctx.starter, %{})
      assert {:error, :platform_call_permission_required} = run_body(ctx, id)
      assert policy(ctx).platform_kill_switch
    end

    test "G3-12 an approver who lost the permission before the step runs does not count", ctx do
      id = start!(ctx, ctx.starter, %{})
      approve = to_approval!(ctx, id, ctx.starter)
      conn = complete(ctx, approve, ctx.second.bearer, %{"approved" => true})
      assert conn.status == 200, conn.resp_body

      Repo.delete_all(
        from(m in Letflow.Identity.GroupMember, where: m.user_id == ^ctx.second.user_id),
        prefix: ctx.p.schema_name
      )

      PlatformStepRunner.run_due(ctx.p.schema_name)
      assert status(ctx, id) == :error
      assert policy(ctx).platform_kill_switch
    end

    test "G3-13 the approval of one instance does not carry another", ctx do
      approved = start!(ctx, ctx.starter, %{})
      approve = to_approval!(ctx, approved, ctx.starter)
      conn = complete(ctx, approve, ctx.second.bearer, %{"approved" => true})
      assert conn.status == 200, conn.resp_body

      other = start!(ctx, ctx.starter, %{})
      assert {:error, :platform_call_permission_required} = run_body(ctx, other)
      assert policy(ctx).platform_kill_switch
    end
  end

  defp run_body(ctx, instance_id) do
    Body.run(%{
      inputs: %{
        "tenant_id" => ctx.a.tenant_id,
        "setting" => "kill_switch",
        "value" => false,
        "reason" => "direct"
      },
      dispatch: %{instance_id: instance_id, tenant_id: ctx.p.tenant_id}
    })
  end
end

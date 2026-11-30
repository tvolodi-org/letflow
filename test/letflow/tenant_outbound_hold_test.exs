defmodule Letflow.TenantOutboundHoldTest do
  @moduledoc """
  T-3440 (Q3 of the one-tenant restore): restore mode. `Letflow.Release.hold_outbound/1` sets
  `public.tenant_schemas.outbound_held_at`; the tenant's outgoing mail and webhooks wait until
  `release_outbound/1`.

  | ID | What it proves |
  |---|---|
  | OH1 | hold/release change `outbound_held_at` only; resume and reactivate keep the hold |
  | OH2 | a name outside the registry and the platform tenant are refused |
  | OH3 | a held notification step stays PENDING and unclaimed; release sends it once; another tenant sends |
  | OH4 | a manual retry and a direct dispatch are refused and change nothing; no row is given up |
  | OH5 | a hold that lands after the claim puts the row back to pending |
  | OH6 | a user mail is not sent and not logged while held |
  | OH7 | a webhook is not sent while held; release sends it once; another tenant's is sent |
  | OH8 | a hold between two webhook attempts stops the second one |

  `async: false`: committed tenant schemas, application env.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Definitions
  alias Letflow.Engine
  alias Letflow.Engine.NotifyStepRunner
  alias Letflow.Identity
  alias Letflow.Identity.Tenant
  alias Letflow.Identity.User
  alias Letflow.LoginDiscoveryNotifierDouble, as: Double
  alias Letflow.NotificationSteps.Dispatcher
  alias Letflow.Notifications
  alias Letflow.Notifications.Delivery
  alias Letflow.PlatformFunctions.Dispatcher.StepDispatch
  alias Letflow.PlatformTenant
  alias Letflow.Release
  alias Letflow.Repo
  alias Letflow.Secrets
  alias Letflow.Test.SandboxAutoMode
  alias Letflow.Test.SmtpHelpers, as: S
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.Registration
  alias Letflow.Webhooks
  alias Letflow.Webhooks.Subscription
  alias Letflow.WebhookTestServer

  @notifier Letflow.LoginDiscovery.Notifier

  setup do
    on_exit(fn -> SandboxAutoMode.exit_auto_mode!(Repo) end)
    S.put_app_env!(@notifier, adapter: Double, timeout_ms: 100, max_concurrent: 5)
    Application.put_env(:letflow, :webhook_ssrf_validation_enabled, false)
    on_exit(fn -> Application.delete_env(:letflow, :webhook_ssrf_validation_enabled) end)
    Double.set_owner(self())
    on_exit(&Double.reset/0)
    :ok
  end

  # ── helpers ──────────────────────────────────────────────────────────────────

  defp plain_tenant(prefix), do: TenantFixture.provisioned_tenant!(slug_prefix: prefix)

  defp registration(fx), do: Repo.get_by!(Registration, tenant_id: fx.tenant_id)

  defp quiet(fun) do
    ExUnit.CaptureIO.capture_io(fn -> send(self(), {:result, fun.()}) end)
    assert_received {:result, result}
    result
  end

  defp hold(schema), do: quiet(fn -> Release.hold_outbound(schema, start: false, halt: false) end)

  defp release(schema),
    do: quiet(fn -> Release.release_outbound(schema, start: false, halt: false) end)

  defp unique(prefix), do: "#{prefix}-#{System.unique_integer([:positive, :monotonic])}"

  # A tenant with one instance parked on a mail step.
  defp mail_instance(prefix) do
    fx = plain_tenant(prefix)
    TenantFixture.open_outbound_channel!(fx.schema_name, "email", ["example.com"])
    address = "#{prefix}@example.com"

    declaration = %{
      "template_key" => "tenant_registered",
      "recipient" => %{"var" => "admin_email"},
      "values" => %{
        "tenant_name" => %{"const" => "Acme"},
        "tenant_slug" => %{"const" => "known-co"},
        "registered_by" => %{"const" => "Letflow"}
      }
    }

    graph = %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "notify",
          "node_type" => "SERVICE_TASK",
          "attributes" => %{"notify" => declaration}
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "notify"},
        %{"id" => "e2", "source" => "notify", "target" => "end"}
      ]
    }

    opts = [prefix: fx.schema_name]

    assert {:ok, definition} =
             Definitions.create(
               %{
                 name: unique("t3440"),
                 version: "1.0.0",
                 graph: graph,
                 created_by: Ecto.UUID.generate()
               },
               opts
             )

    assert {:ok, _} =
             Definitions.register_variable_schemas(
               definition.id,
               [%{variable_key: "admin_email", json_schema: %{"type" => "string"}}],
               opts
             )

    assert {:ok, _} = Definitions.activate(definition.id, opts)

    assert {:ok, %{instance_id: instance_id}} =
             Engine.create(
               %{
                 definition_id: definition.id,
                 initial_variables: %{"admin_email" => address},
                 actor_id: Ecto.UUID.generate(),
                 idempotency_key: unique("t3440-start")
               },
               opts
             )

    Map.merge(fx, %{instance_id: instance_id, address: address, declaration: declaration})
  end

  defp step(fx),
    do: Repo.get_by!(StepDispatch, [instance_id: fx.instance_id], prefix: fx.schema_name)

  defp claim_state(row),
    do: Map.take(row, [:status, :attempt_index, :next_attempt_at, :dispatched_at])

  defp recipients do
    receive do
      {:deliver_message, message} -> [message.to | recipients()]
    after
      200 -> []
    end
  end

  # ── OH1 / OH2: the operator functions ────────────────────────────────────────

  test "OH1 hold and release change outbound_held_at only; resume and reactivate keep the hold" do
    fx = plain_tenant("t3440-oh1")
    assert registration(fx).outbound_held_at == nil

    output =
      ExUnit.CaptureIO.capture_io(fn ->
        assert {:ok, %{tenant_id: id, outbound_held_at: %NaiveDateTime{}}} =
                 Release.hold_outbound(fx.schema_name, start: false, halt: false)

        assert id == fx.tenant_id
      end)

    assert output =~ "TENANT_OUTBOUND schema=#{fx.schema_name} held=true held_at="
    assert registration(fx).paused_at == nil
    assert Repo.get!(Tenant, fx.tenant_id).status == :active

    earlier = ~N[2026-01-02 03:04:05]

    from(r in Registration, where: r.tenant_id == ^fx.tenant_id)
    |> Repo.update_all(set: [outbound_held_at: earlier])

    assert {:ok, %{outbound_held_at: ^earlier}} = hold(fx.schema_name)

    assert {:ok, %Tenant{}} = Identity.deactivate_tenant(fx.tenant.slug)
    assert {:ok, %Tenant{}} = Identity.reactivate_tenant(fx.tenant.slug)

    assert {:ok, _} =
             quiet(fn -> Release.resume_tenant(fx.schema_name, start: false, halt: false) end)

    assert registration(fx).outbound_held_at == earlier

    assert {:ok, %{outbound_held_at: nil}} = release(fx.schema_name)
    assert {:ok, %{outbound_held_at: nil}} = release(fx.schema_name)
    assert registration(fx).outbound_held_at == nil
  end

  test "OH2 a name outside the registry is refused and not echoed" do
    unknown = "tenant_" <> String.duplicate("0", 32)

    for name <- [unknown, "public", "tenant_x", "", <<255, 0>>, nil, 7] do
      output =
        ExUnit.CaptureIO.capture_io(fn ->
          assert Release.hold_outbound(name, start: false, halt: false) ==
                   {:error, :not_in_registry}

          assert Release.release_outbound(name, start: false, halt: false) ==
                   {:error, :not_in_registry}
        end)

      assert output == String.duplicate("ERROR not_in_registry\n", 2)
    end
  end

  test "OH2 the platform tenant is never held" do
    fx = plain_tenant("t3440-oh2-platform")
    S.put_app_env!(PlatformTenant, tenant_id: fx.tenant_id)

    assert hold(fx.schema_name) == {:error, :platform_tenant_protected}
    assert registration(fx).outbound_held_at == nil
  end

  # ── OH3 .. OH5: the notification step ────────────────────────────────────────

  test "OH3 a held step stays pending; release sends it once; another tenant is unaffected" do
    held = mail_instance("t3440-oh3-held")
    running = mail_instance("t3440-oh3-running")
    assert {:ok, _} = hold(held.schema_name)
    before = step(held)
    assert before.status == :pending

    NotifyStepRunner.run_tick()
    NotifyStepRunner.run_tick()

    sent = recipients()
    assert running.address in sent
    refute held.address in sent
    assert step(running).status == :advanced
    assert claim_state(step(held)) == claim_state(before)
    assert Repo.all(Delivery, prefix: held.schema_name) == []

    assert {:ok, _} = release(held.schema_name)
    NotifyStepRunner.run_tick()
    NotifyStepRunner.run_tick()

    assert Enum.count(recipients(), &(&1 == held.address)) == 1
    assert step(held).status == :advanced
  end

  test "OH4 a manual retry and a direct dispatch are refused; a spent row is not given up" do
    held = mail_instance("t3440-oh4")
    assert {:ok, _} = hold(held.schema_name)

    opts = [prefix: held.schema_name, trigger_ref: held.instance_id, labels: %{}]
    variables = %{"admin_email" => held.address}

    assert Dispatcher.retry(held.declaration, variables, opts) ==
             {:error, :notify_outbound_held}

    # A row that used up its automatic attempts is not given up while held.
    from(d in StepDispatch, where: d.instance_id == ^held.instance_id)
    |> Repo.update_all([set: [attempt_index: 5]], prefix: held.schema_name)

    before = step(held)
    NotifyStepRunner.run_due(held.schema_name)
    assert claim_state(step(held)) == claim_state(before)

    assert NotifyStepRunner.retry(before, held.schema_name) == {:error, :notify_outbound_held}
    assert claim_state(step(held)) == claim_state(before)

    # A failed step stays failed: the refused retry does not reset it.
    from(d in StepDispatch, where: d.instance_id == ^held.instance_id)
    |> Repo.update_all([set: [status: :given_up]], prefix: held.schema_name)

    failed = step(held)
    assert NotifyStepRunner.retry(failed, held.schema_name) == {:error, :notify_outbound_held}
    assert claim_state(step(held)) == claim_state(failed)
    assert recipients() == []
  end

  test "OH5 a hold that lands after the claim puts the row back to pending" do
    fx = mail_instance("t3440-oh5")
    before = step(fx)
    test_pid = self()
    handler = unique("t3440-oh5")

    # Sets the hold right after the claim's own UPDATE, in the claim's process.
    :telemetry.attach(
      handler,
      [:letflow, :repo, :query],
      fn _event, _measure, %{query: query}, _config ->
        if self() == test_pid and query =~ ~r/^UPDATE .*platform_step_dispatches/ and
             Process.get(:t3440_held) == nil do
          Process.put(:t3440_held, true)
          {:ok, _} = Letflow.TenantProvisioning.hold_outbound_schema(fx.schema_name)
        end
      end,
      nil
    )

    on_exit(fn -> :telemetry.detach(handler) end)

    NotifyStepRunner.run_due(fx.schema_name)

    assert Process.get(:t3440_held)
    assert recipients() == []
    row = step(fx)
    assert row.status == :pending
    assert row.attempt_index == before.attempt_index
    assert row.last_failure_kind == nil

    assert {:ok, _} = release(fx.schema_name)
    NotifyStepRunner.run_due(fx.schema_name)
    assert recipients() == [fx.address]
    assert step(fx).status == :advanced
  end

  # ── OH6: the mail to a user of the tenant ────────────────────────────────────

  test "OH6 a user mail is not sent and not logged while held" do
    fx = plain_tenant("t3440-oh6")
    TenantFixture.open_outbound_channel!(fx.schema_name, "email", ["example.com"])

    user =
      Repo.insert!(
        %User{
          username: unique("t3440"),
          display_name: "T-3440",
          email: "t3440-oh6@example.com",
          password_hash: "not-a-hash"
        },
        prefix: fx.schema_name
      )

    values = fn _user, _prefix, _tenant ->
      %{"tenant_name" => "Acme", "tenant_slug" => "known-co", "registered_by" => "Letflow"}
    end

    send_it = fn ->
      Notifications.deliver(
        "tenant_registered",
        user.id,
        Ecto.UUID.generate(),
        values,
        fx.schema_name,
        fx.tenant_id
      )
    end

    assert {:ok, _} = hold(fx.schema_name)
    assert send_it.() == :ok
    assert recipients() == []
    assert Repo.all(Delivery, prefix: fx.schema_name) == []

    assert {:ok, _} = release(fx.schema_name)
    assert send_it.() == :ok
    assert recipients() == [user.email]
  end

  # ── OH7 / OH8: the webhook ───────────────────────────────────────────────────

  defp subscription!(fx, target_url) do
    id = Ecto.UUID.generate()

    {:ok, secret} =
      Secrets.put(%{
        tenant_id: fx.tenant_id,
        namespace: "webhook",
        name: id,
        purpose: :webhook_hmac,
        plaintext: "lf_whsec_" <> String.duplicate("a", 64),
        created_by: "system:test_helper"
      })

    %Subscription{}
    |> Subscription.insert_changeset(%{
      id: id,
      tenant_id: fx.tenant_id,
      target_url: target_url,
      secret_ref: secret.reference,
      secret_key_id: secret.key_id,
      description: nil,
      event_types: [],
      created_at: DateTime.utc_now() |> DateTime.truncate(:second)
    })
    |> Repo.insert!(prefix: fx.schema_name)
  end

  # A server that reports every request to the test and answers `status`.
  defp server(status, on_request \\ fn -> :ok end) do
    test_pid = self()

    WebhookTestServer.start_with_responder(fn _request ->
      on_request.()
      send(test_pid, :webhook_request)
      {status, "{}"}
    end)
  end

  defp attempts(fx), do: Repo.all(Webhooks.Delivery, prefix: fx.schema_name)

  test "OH7 a held webhook is not sent; release sends it once; another tenant's is sent" do
    held = plain_tenant("t3440-oh7-held")
    running = plain_tenant("t3440-oh7-running")
    held_sub = subscription!(held, server(200).url)
    running_sub = subscription!(running, server(200).url)
    assert {:ok, _} = hold(held.schema_name)

    assert Webhooks.deliver(held_sub, "t3440.event", %{"n" => 1}) == {:error, :outbound_held}
    refute_receive :webhook_request, 200
    assert attempts(held) == []

    reloaded = Repo.get!(Subscription, held_sub.id, prefix: held.schema_name)
    assert %{consecutive_failures: 0, status: :ACTIVE} = reloaded

    assert {:ok, %{status: :SUCCESS}} =
             Webhooks.deliver(running_sub, "t3440.event", %{"n" => 1})

    assert_receive :webhook_request

    assert {:ok, _} = release(held.schema_name)
    assert {:ok, %{status: :SUCCESS}} = Webhooks.deliver(held_sub, "t3440.event", %{"n" => 1})
    assert_receive :webhook_request
    refute_receive :webhook_request, 200
    assert length(attempts(held)) == 1
  end

  test "OH8 a hold between two attempts stops the next one" do
    fx = plain_tenant("t3440-oh8")

    failing =
      server(500, fn ->
        {:ok, _} = Letflow.TenantProvisioning.hold_outbound_schema(fx.schema_name)
      end)

    subscription = subscription!(fx, failing.url)

    assert Webhooks.deliver(subscription, "t3440.event", %{"n" => 1}) ==
             {:error, :outbound_held}

    assert_receive :webhook_request
    refute_receive :webhook_request, 200
    assert [%{status: :FAILED, attempt_count: 1}] = attempts(fx)
  end
end

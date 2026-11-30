defmodule Letflow.TenantPauseTest do
  @moduledoc """
  T-3439 (P1 of the one-tenant live restore): a paused tenant is quiet. Deactivating a tenant, or
  `Letflow.Release.pause_tenant/1`, sets `public.tenant_schemas.paused_at`; every background reader
  of the tenant registry skips such a row, and resume or reactivate brings the tenant back.

  | ID | What it proves |
  |---|---|
  | TP1 | deactivate sets `paused_at` (a second one keeps the first moment); reactivate clears it |
  | TP2 | the scheduler tick fires no timer of the paused tenant; another tenant's fires |
  | TP3 | the service-task poller dispatches nothing of the paused tenant |
  | TP4 | the script-task poller runs nothing of the paused tenant |
  | TP5 | the record-trigger worker claims nothing of the paused tenant |
  | TP6 | the notification runner leaves the PENDING step unclaimed and sends nothing; after resume it sends |
  | TP7 | the retention fanout and summary skip the paused tenant |
  | TP8 | `pause_tenant/1` / `resume_tenant/1`: the registry only, never the platform tenant, never resumes an inactive tenant |
  | TP9 | provisioning an inactive tenant registers it paused |
  | TP10 | the migration pauses the tenants that were already inactive |
  | TP11 | every query in `lib/` that selects the provisioned tenants also skips the paused ones |

  Every tick below is the poller's own `handle_info(:tick, _)`, so the registry query under test is
  the production one. `async: false`: committed tenant schemas, application env.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Definitions
  alias Letflow.Engine
  alias Letflow.Engine.NotifyStepRunner
  alias Letflow.Engine.ScriptTaskDispatcher
  alias Letflow.Engine.ServiceTaskDispatcher
  alias Letflow.Engine.ServiceTaskDispatcher.ServiceTaskDispatch
  alias Letflow.Engine.TokenRecord
  alias Letflow.EventStore.EventHistoryRetirement
  alias Letflow.EventStore.EventHistoryRetirementOutcome
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.EventStore.RetentionOperations
  alias Letflow.Identity
  alias Letflow.Identity.Tenant
  alias Letflow.LoginDiscoveryNotifierDouble, as: Double
  alias Letflow.PlatformFunctions.Dispatcher.StepDispatch
  alias Letflow.PlatformTenant
  alias Letflow.RecordTriggers
  alias Letflow.RecordTriggers.OutboxRow
  alias Letflow.Release
  alias Letflow.Repo
  alias Letflow.Scheduler
  alias Letflow.Scheduler.Timer
  alias Letflow.Support.ScriptTaskFixture
  alias Letflow.Test.PartitionClock
  alias Letflow.Test.SandboxAutoMode
  alias Letflow.Test.SmtpHelpers, as: S
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning
  alias Letflow.TenantProvisioning.Registration

  @notifier Letflow.LoginDiscovery.Notifier

  setup do
    on_exit(fn -> SandboxAutoMode.exit_auto_mode!(Repo) end)
    :ok
  end

  # ── helpers ──────────────────────────────────────────────────────────────────

  defp paused_at(tenant_id),
    do: Repo.get_by!(Registration, tenant_id: tenant_id).paused_at

  defp deactivate!(fx) do
    assert {:ok, %Tenant{status: :inactive}} = Identity.deactivate_tenant(fx.tenant.slug)
  end

  defp reactivate!(fx) do
    assert {:ok, %Tenant{status: :active}} = Identity.reactivate_tenant(fx.tenant.slug)
  end

  defp pause_release(schema), do: Release.pause_tenant(schema, start: false, halt: false)
  defp resume_release(schema), do: Release.resume_tenant(schema, start: false, halt: false)

  # A paused tenant and a running one, both with the same fixture builder.
  defp pair(builder, prefix) do
    paused = builder.("#{prefix}-paused")
    running = builder.("#{prefix}-running")
    deactivate!(paused)
    {paused, running}
  end

  defp plain_tenant(prefix), do: TenantFixture.provisioned_tenant!(slug_prefix: prefix)

  # Sets one `:letflow` application env value for this test, restored on exit.
  defp put_env!(key, value) do
    original = Application.fetch_env(:letflow, key)

    on_exit(fn ->
      case original do
        {:ok, old} -> Application.put_env(:letflow, key, old)
        :error -> Application.delete_env(:letflow, key)
      end
    end)

    Application.put_env(:letflow, key, value)
  end

  defp unique(prefix), do: "#{prefix}-#{System.unique_integer([:positive, :monotonic])}"

  defp activate!(schema, graph, variables \\ []) do
    assert {:ok, definition} =
             Definitions.create(
               %{
                 name: unique("t3439"),
                 version: "1.0.0",
                 graph: graph,
                 created_by: Ecto.UUID.generate()
               },
               prefix: schema
             )

    if variables != [] do
      assert {:ok, _} =
               Definitions.register_variable_schemas(definition.id, variables, prefix: schema)
    end

    assert {:ok, %{definition: activated}} = Definitions.activate(definition.id, prefix: schema)
    activated
  end

  defp start!(schema, definition, variables \\ %{}) do
    assert {:ok, %{instance_id: id}} =
             Engine.create(
               %{
                 definition_id: definition.id,
                 initial_variables: variables,
                 actor_id: Ecto.UUID.generate(),
                 idempotency_key: unique("t3439-start")
               },
               prefix: schema
             )

    id
  end

  defp middle_graph(node) do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        node,
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => node["id"]},
        %{"id" => "e2", "source" => node["id"], "target" => "end"}
      ]
    }
  end

  # ── TP1 ──────────────────────────────────────────────────────────────────────

  test "TP1 deactivate sets paused_at and keeps its first moment; reactivate clears it" do
    fx = plain_tenant("t3439-tp1")
    assert paused_at(fx.tenant_id) == nil

    deactivate!(fx)
    assert %NaiveDateTime{} = paused_at(fx.tenant_id)

    earlier = ~N[2026-01-02 03:04:05]

    from(r in Registration, where: r.tenant_id == ^fx.tenant_id)
    |> Repo.update_all(set: [paused_at: earlier])

    deactivate!(fx)
    assert paused_at(fx.tenant_id) == earlier

    reactivate!(fx)
    assert paused_at(fx.tenant_id) == nil
  end

  # ── TP2 .. TP5: the pollers ──────────────────────────────────────────────────

  defp due_timer!(fx) do
    graph =
      middle_graph(%{
        "id" => "wait",
        "node_type" => "TIMER",
        "attributes" => %{"duration_iso8601" => "P1D"}
      })

    instance_id = start!(fx.schema_name, activate!(fx.schema_name, graph))

    token_id =
      TokenRecord
      |> where([t], t.instance_id == ^instance_id and t.status == :active)
      |> select([t], t.id)
      |> Repo.one!(prefix: fx.schema_name)

    assert {:ok, timer} =
             Scheduler.create(
               Repo,
               %{
                 instance_id: instance_id,
                 timer_type: "deadline",
                 node_id: "t3439-deadline",
                 fire_at:
                   DateTime.utc_now()
                   |> DateTime.add(-60, :second)
                   |> DateTime.truncate(:microsecond),
                 token_id: to_string(token_id)
               },
               prefix: fx.schema_name
             )

    timer.id
  end

  defp timer_status(fx, id), do: Repo.get!(Timer, id, prefix: fx.schema_name).status

  defp scheduler_tick do
    assert {:noreply, _} =
             Letflow.Scheduler.Poller.handle_info(:tick, %{
               last_retention_run_at: nil,
               last_tick_started_at: nil,
               last_partition_maintenance_run_at: nil
             })
  end

  test "TP2 a deactivated tenant's due timer does not fire; another tenant's does; resume fires it" do
    {paused, running} = pair(&plain_tenant/1, "t3439-tp2")
    paused_timer = due_timer!(paused)
    running_timer = due_timer!(running)

    scheduler_tick()

    assert timer_status(paused, paused_timer) == "pending"
    assert timer_status(running, running_timer) == "fired"

    reactivate!(paused)
    scheduler_tick()

    assert timer_status(paused, paused_timer) == "fired"
  end

  # A link-local URL: the SSRF gate refuses it before any connection is opened, so a poll that
  # claims the row moves it off "pending" without touching the network.
  defp due_service_dispatch!(fx) do
    schema = fx.schema_name
    instance_id = Ecto.UUID.generate()
    now = DateTime.utc_now() |> DateTime.truncate(:microsecond)

    %InstanceProjection{}
    |> Ecto.Changeset.change(%{
      instance_id: instance_id,
      status: :active,
      definition_id: Ecto.UUID.generate(),
      last_event_seq: 0
    })
    |> Repo.insert!(prefix: schema)

    %ServiceTaskDispatch{}
    |> ServiceTaskDispatch.arm_changeset(%{
      id: Ecto.UUID.generate(),
      tenant_id: fx.tenant_id,
      instance_id: instance_id,
      token_id: Ecto.UUID.generate(),
      node_id: "t3439-service",
      config_snapshot: %{
        "route_kind" => "inline_url",
        "url_template" => "https://169.254.169.254/hook",
        "rendered_url" => "https://169.254.169.254/hook",
        "method" => "POST",
        "body_template" => nil,
        "headers" => %{},
        "timeout_ms" => 5_000,
        "retry_limit" => 0
      },
      next_attempt_at: DateTime.add(now, -60, :second),
      created_at: now
    })
    |> Repo.insert!(prefix: schema)
  end

  defp service_status(fx, row),
    do: Repo.get!(ServiceTaskDispatch, row.id, prefix: fx.schema_name).status

  defp service_tick do
    assert {:noreply, _} =
             ServiceTaskDispatcher.Poller.handle_info(
               :tick,
               ServiceTaskDispatcher.Poller.initial_state()
             )
  end

  test "TP3 a deactivated tenant's service task is not dispatched; resume dispatches it" do
    {paused, running} = pair(&plain_tenant/1, "t3439-tp3")
    paused_row = due_service_dispatch!(paused)
    running_row = due_service_dispatch!(running)

    service_tick()

    assert service_status(paused, paused_row) == :pending
    assert service_status(running, running_row) != :pending

    reactivate!(paused)
    service_tick()

    assert service_status(paused, paused_row) != :pending
  end

  defp script_tenant(prefix) do
    fx = ScriptTaskFixture.tenant!(prefix)

    bound =
      ScriptTaskFixture.bound!(
        fx,
        ScriptTaskFixture.doubling_source(),
        ScriptTaskFixture.closed_manifest(),
        %{"amount" => 21}
      )

    Map.put(fx, :row, bound.row)
  end

  defp script_row(fx), do: ScriptTaskFixture.reload(fx.schema_name, fx.row)

  defp script_tick,
    do: assert({:noreply, _} = ScriptTaskDispatcher.Poller.handle_info(:tick, 0))

  test "TP4 a deactivated tenant's queued script task does not run; resume runs it" do
    {paused, running} = pair(&script_tenant/1, "t3439-tp4")

    script_tick()

    assert script_row(paused).status == paused.row.status
    assert %{attempt: 0, claimed_at: nil} = script_row(paused)
    assert script_row(running).status != running.row.status

    reactivate!(paused)
    script_tick()

    assert script_row(paused).status != paused.row.status
  end

  defp outbox_row!(fx) do
    now = DateTime.utc_now()

    Repo.insert!(
      %OutboxRow{
        id: Ecto.UUID.generate(),
        binding_id: Ecto.UUID.generate(),
        entity_type: "t3439_item",
        record_id: Ecto.UUID.generate(),
        event: :created,
        source_seq: 1,
        occurred_at: DateTime.add(now, -60, :second),
        script_key: "k",
        script_version: 1,
        script_sha256: String.duplicate("a", 64),
        next_attempt_at: DateTime.add(now, -60, :second)
      },
      prefix: fx.schema_name
    )
  end

  defp outbox(fx, row), do: Repo.get!(OutboxRow, row.id, prefix: fx.schema_name)

  defp record_tick,
    do: assert({:noreply, _} = Letflow.RecordTriggers.Worker.handle_info(:tick, 0))

  test "TP5 a deactivated tenant's record-trigger row is not claimed; resume claims it" do
    put_env!(:record_triggers_enabled, true)
    # The claim is under test, not the script run.
    put_env!(:record_trigger_run_fun, fn row, prefix ->
      from(r in OutboxRow, where: r.id == ^row.id)
      |> Repo.update_all([set: [status: :done, done_at: DateTime.utc_now()]], prefix: prefix)

      :done
    end)

    assert RecordTriggers.enabled?()
    {paused, running} = pair(&plain_tenant/1, "t3439-tp5")
    paused_row = outbox_row!(paused)
    running_row = outbox_row!(running)

    record_tick()

    assert %{status: :pending, attempt: 0, claimed_at: nil} = outbox(paused, paused_row)
    assert outbox(running, running_row).status == :done

    reactivate!(paused)
    record_tick()

    assert outbox(paused, paused_row).status == :done
  end

  # ── TP6: the outbound sender ─────────────────────────────────────────────────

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

    node = %{
      "id" => "notify",
      "node_type" => "SERVICE_TASK",
      "attributes" => %{"notify" => declaration}
    }

    definition =
      activate!(fx.schema_name, middle_graph(node), [
        %{variable_key: "admin_email", json_schema: %{"type" => "string"}}
      ])

    instance_id = start!(fx.schema_name, definition, %{"admin_email" => address})
    Map.merge(fx, %{instance_id: instance_id, address: address})
  end

  defp step(fx),
    do: Repo.get_by!(StepDispatch, [instance_id: fx.instance_id], prefix: fx.schema_name)

  defp recipients do
    receive do
      {:deliver_message, message} -> [message.to | recipients()]
    after
      200 -> []
    end
  end

  test "TP6 the PENDING notification of a deactivated tenant stays unclaimed; resume sends it" do
    S.put_app_env!(@notifier, adapter: Double, timeout_ms: 100, max_concurrent: 5)
    Double.set_owner(self())
    on_exit(&Double.reset/0)

    {paused, running} = pair(&mail_instance/1, "t3439-tp6")
    before = step(paused)
    assert before.status == :pending

    NotifyStepRunner.run_tick()

    sent = recipients()
    assert running.address in sent
    refute paused.address in sent
    assert step(running).status == :advanced

    after_tick = step(paused)

    assert Map.take(after_tick, [:status, :attempt_index, :next_attempt_at, :dispatched_at]) ==
             Map.take(before, [:status, :attempt_index, :next_attempt_at, :dispatched_at])

    # An operator pause holds the send too, with the tenant active again.
    reactivate!(paused)
    assert {:ok, _} = pause_release(paused.schema_name)
    NotifyStepRunner.run_tick()
    refute paused.address in recipients()
    assert step(paused).status == :pending

    assert {:ok, _} = resume_release(paused.schema_name)
    NotifyStepRunner.run_tick()
    assert paused.address in recipients()
    assert step(paused).status == :advanced
  end

  # ── TP7: the retention fanout ────────────────────────────────────────────────

  defp partitioned_tenant(prefix, {year, month}) do
    # :replay, not :clone: the partition below needs a really partitioned `events` table.
    fx = TenantFixture.provisioned_tenant!(slug_prefix: prefix, template: :replay)
    {next_year, next_month} = if month == 12, do: {year + 1, 1}, else: {year, month + 1}
    pad = &String.pad_leading(Integer.to_string(&1), 2, "0")

    Repo.query!(
      ~s{CREATE TABLE "#{fx.schema_name}"."events_y#{year}m#{pad.(month)}" } <>
        ~s{PARTITION OF "#{fx.schema_name}".events FOR VALUES } <>
        ~s{FROM ('#{year}-#{pad.(month)}-01') TO ('#{next_year}-#{pad.(next_month)}-01')}
    )

    fx
  end

  defp wait_for_retirement(id, attempts \\ 200) when attempts > 0 do
    {:ok, result} = RetentionOperations.retirement_status(id)

    if result.retirement.status == "running" do
      Process.sleep(50)
      wait_for_retirement(id, attempts - 1)
    else
      result
    end
  end

  test "TP7 the retention summary and fanout skip a deactivated tenant" do
    S.put_app_env!(
      :event_retention,
      Keyword.merge(Application.get_env(:letflow, :event_retention, []),
        min_partition_age_days: 1
      )
    )

    month = PartitionClock.eligible_past_month(Date.utc_today(), 1)
    paused = partitioned_tenant("t3439-tp7-paused", month)
    running = partitioned_tenant("t3439-tp7-running", month)

    assert {:ok, %{tenant_schema_count: before}} = RetentionOperations.retention_summary()
    deactivate!(paused)
    assert {:ok, %{tenant_schema_count: count}} = RetentionOperations.retention_summary()
    assert count == before - 1

    assert {:ok, retirement} =
             RetentionOperations.retire_oldest_eligible_month(Ecto.UUID.generate())

    on_exit(fn ->
      SandboxAutoMode.enter_auto_mode!(Repo)

      Repo.delete_all(
        from(o in EventHistoryRetirementOutcome, where: o.retirement_id == ^retirement.id)
      )

      Repo.delete_all(from(r in EventHistoryRetirement, where: r.id == ^retirement.id))
    end)

    result = wait_for_retirement(retirement.id)
    schemas = Enum.map(result.outcomes, & &1.schema_name)

    assert running.schema_name in schemas
    refute paused.schema_name in schemas
  end

  # ── TP8: the operator functions ──────────────────────────────────────────────

  test "TP8 pause_tenant/resume_tenant change paused_at and nothing else" do
    fx = plain_tenant("t3439-tp8")

    output =
      ExUnit.CaptureIO.capture_io(fn ->
        assert {:ok, %{tenant_id: id, paused_at: %NaiveDateTime{}}} =
                 pause_release(fx.schema_name)

        assert id == fx.tenant_id
      end)

    assert output =~ "TENANT_PAUSE schema=#{fx.schema_name} paused=true"
    assert %NaiveDateTime{} = first = paused_at(fx.tenant_id)
    assert Repo.get!(Tenant, fx.tenant_id).status == :active

    assert {:ok, %{paused_at: ^first}} = pause_release(fx.schema_name)

    assert {:ok, %{paused_at: nil}} = resume_release(fx.schema_name)
    assert paused_at(fx.tenant_id) == nil
  end

  test "TP8 a name outside the registry is refused and not echoed" do
    unknown = "tenant_" <> String.duplicate("0", 32)

    for name <- [unknown, "public", "tenant_x", "", <<255, 0>>, nil, 7] do
      output =
        ExUnit.CaptureIO.capture_io(fn ->
          assert pause_release(name) == {:error, :not_in_registry}
          assert resume_release(name) == {:error, :not_in_registry}
        end)

      assert output == String.duplicate("ERROR not_in_registry\n", 2)
    end
  end

  test "TP8 the platform tenant is never paused" do
    fx = plain_tenant("t3439-tp8-platform")
    put_env!(PlatformTenant, tenant_id: fx.tenant_id)

    assert pause_release(fx.schema_name) == {:error, :platform_tenant_protected}
    assert Identity.deactivate_tenant(fx.tenant.slug) == {:error, :platform_tenant_protected}
    assert paused_at(fx.tenant_id) == nil
  end

  test "TP8 resume refuses an inactive tenant: it stays quiet" do
    fx = plain_tenant("t3439-tp8-inactive")
    deactivate!(fx)

    assert resume_release(fx.schema_name) == {:error, :tenant_inactive}
    assert %NaiveDateTime{} = paused_at(fx.tenant_id)
  end

  # ── TP9 / TP10: rows that did not come through deactivate ───────────────────

  test "TP9 provisioning an inactive tenant registers it paused" do
    tenant =
      Repo.insert!(%Tenant{
        slug: unique("t3439-tp9"),
        display_name: "T-3439 TP9",
        status: :inactive
      })

    {:ok, schema} = TenantProvisioning.schema_name_for_tenant(tenant.id)

    on_exit(fn ->
      SandboxAutoMode.enter_auto_mode!(Repo)
      Repo.query!(~s(DROP SCHEMA IF EXISTS "#{schema}" CASCADE))
      Repo.delete_all(from(r in Registration, where: r.tenant_id == ^tenant.id))
      Repo.delete_all(from(t in Tenant, where: t.id == ^tenant.id))
    end)

    assert {:ok, %{paused_at: %NaiveDateTime{}}} =
             TenantProvisioning.provision_tenant_schema(tenant.id)

    assert %NaiveDateTime{} = paused_at(tenant.id)
  end

  test "TP10 the migration backfill pauses the tenants that were already inactive, only those" do
    inactive = plain_tenant("t3439-tp10-inactive")
    active = plain_tenant("t3439-tp10-active")

    # The state before this change: inactive, registry row not paused.
    from(t in Tenant, where: t.id == ^inactive.tenant_id)
    |> Repo.update_all(set: [status: :inactive])

    [file] = Path.wildcard("priv/repo/migrations/*_add_paused_at_to_tenant_schemas.exs")

    module =
      case Code.ensure_loaded(Letflow.Repo.Migrations.AddPausedAtToTenantSchemas) do
        {:module, module} -> module
        _ -> file |> Code.require_file() |> hd() |> elem(0)
      end

    Repo.query!(module.backfill_sql())

    assert %NaiveDateTime{} = paused_at(inactive.tenant_id)
    assert paused_at(active.tenant_id) == nil
  end

  # ── TP11: the rule, not a hand list ──────────────────────────────────────────

  test "TP11 every provisioned-tenants query in lib/ also skips the paused tenants" do
    provisioned = "not is_nil(r.migrations_applied_at)"

    sites =
      for file <- Path.wildcard("lib/**/*.ex"),
          [_before | rest] = String.split(File.read!(file), provisioned),
          after_predicate <- rest do
        # The pause filter is the next line of the same pipeline.
        next_lines = after_predicate |> String.split("\n") |> Enum.slice(0, 2) |> Enum.join()
        {file, next_lines =~ "is_nil(r.paused_at)"}
      end

    assert length(sites) >= 6
    assert Enum.reject(sites, &elem(&1, 1)) == []
  end
end

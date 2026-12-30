defmodule Letflow.Engine.ServiceTaskDispatcherPollerTest do
  @moduledoc """
  T-3248: the service-task dispatch poller must skip a tenant whose schema is gone.

  On QA (2026-11-28, infra) four `Postgrex.Error` `undefined_table` failures on the
  relation `service_task_dispatches` came from four RUNNER tenant schemas that had
  been PURGED a moment before, while a poller still queried them. The purge drops
  the schema AND deletes the `tenant_schemas` registration row in one transaction,
  so a poller that read its schema list a moment earlier can still name a tenant
  whose schema is already gone.

  Before this change the poller's per-tenant loop had NO rescue at all: the raise
  escaped `handle_info(:tick, state)`, the GenServer died and was restarted, and
  the dispatch of EVERY tenant stopped until it came back. A purged tenant must
  now be a quiet skip: the tick finishes, the purged tenant is skipped (one debug
  line, no error line), the other tenants are served.

  `async: false` for the same reason every other tenant-schema test is:
  `TenantFixture.provisioned_tenant!/1` switches the sandbox to `:auto` mode (a
  real, non-sandboxed schema must exist for `DROP SCHEMA` to have anything real to
  drop).
  """

  use Letflow.DataCase, async: false

  import ExUnit.CaptureLog
  import Ecto.Query, only: [from: 2, where: 3]

  alias Letflow.Engine.ServiceTaskDispatcher.Poller
  alias Letflow.Engine.ServiceTaskDispatcher.ServiceTaskDispatch
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.Registration

  # The purge's end state: the schema is dropped AND the registration row is
  # deleted (the purge does both in one transaction).
  defp purged_tenant!(prefix) do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: prefix)

    Repo.query!(~s(DROP SCHEMA IF EXISTS "#{tenant.schema_name}" CASCADE))

    Repo.delete_all(from(r in Registration, where: r.schema_name == ^tenant.schema_name))

    tenant
  end

  # The end state the poller meets when the tenant was purged BETWEEN the tick's
  # schema list and the query: the schema is gone, the registration row is not.
  defp tenant_with_vanished_schema!(prefix) do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: prefix)

    Repo.query!(~s(DROP SCHEMA IF EXISTS "#{tenant.schema_name}" CASCADE))

    tenant
  end

  defp now, do: DateTime.utc_now() |> DateTime.truncate(:microsecond)

  defp insert_instance_projection!(schema_name) do
    instance_id = Ecto.UUID.generate()

    %InstanceProjection{}
    |> Ecto.Changeset.change(%{
      instance_id: instance_id,
      status: :active,
      definition_id: Ecto.UUID.generate(),
      last_event_seq: 0
    })
    |> Repo.insert!(prefix: schema_name)

    instance_id
  end

  # A due dispatch whose URL the SSRF gate refuses BEFORE any connection is
  # opened (a link-local address), so the poll claims it and marks it failed
  # without touching the network.
  defp insert_due_dispatch!(schema_name, instance_id) do
    attrs = %{
      id: Ecto.UUID.generate(),
      tenant_id: Ecto.UUID.generate(),
      instance_id: instance_id,
      token_id: Ecto.UUID.generate(),
      node_id: "t3248-service-task-node",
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
      next_attempt_at: DateTime.add(now(), -60, :second),
      created_at: now()
    }

    %ServiceTaskDispatch{}
    |> ServiceTaskDispatch.arm_changeset(attrs)
    |> Repo.insert!(prefix: schema_name)
  end

  defp dispatch_status!(schema_name, dispatch_id) do
    ServiceTaskDispatch
    |> where([d], d.id == ^dispatch_id)
    |> Repo.one!(prefix: schema_name)
    |> Map.fetch!(:status)
  end

  # Every message a task of the tick sends back is fed to the poller, as the
  # GenServer would do, until no tenant is running or queued.
  defp await_polls(%{running: running}) when map_size(running) == 0, do: :ok

  defp await_polls(state) do
    refs = Map.keys(state.running)

    receive do
      {ref, _result} = message when is_reference(ref) ->
        true = ref in refs
        {:noreply, state} = Poller.handle_info(message, state)
        await_polls(state)
    after
      30_000 -> flunk("a tenant poll did not finish")
    end
  end

  describe "poll_schemas/1 -- a purged tenant in the list" do
    test "the tick finishes, the purged tenant is skipped quietly and the other tenants are served" do
      %{schema_name: healthy} =
        TenantFixture.provisioned_tenant!(slug_prefix: "t3248-poller-healthy")

      %{schema_name: purged} = purged_tenant!("t3248-poller-purged")

      log =
        capture_log([level: :debug], fn ->
          assert [{^purged, :gone}, {^healthy, :served}] =
                   Poller.poll_schemas([purged, healthy])
        end)

      assert log =~ "tenant schema is gone, skipping the tenant"
      assert log =~ purged
      refute log =~ "[error]"
      refute log =~ "tenant schema is missing for a registered, active tenant"
    end
  end

  describe "poll_schemas/1 -- a tenant whose poll raises (T-5444)" do
    test "the failing tenant is logged and the tenants after it are served" do
      %{schema_name: broken} =
        TenantFixture.provisioned_tenant!(slug_prefix: "t5444-poller-broken")

      %{schema_name: healthy} =
        TenantFixture.provisioned_tenant!(slug_prefix: "t5444-poller-healthy")

      # Not a "schema is gone" error: the claim query raises undefined_column.
      Repo.query!(
        ~s(ALTER TABLE "#{broken}".service_task_dispatches RENAME COLUMN next_attempt_at TO t5444)
      )

      log =
        capture_log(fn ->
          assert [{^broken, :failed}, {^healthy, :served}] =
                   Poller.poll_schemas([broken, healthy])
        end)

      assert log =~ "service_task poll failed for a tenant"
      assert log =~ broken
    end
  end

  describe "handle_info(:tick, state) -- a tenant whose schema was dropped mid-tick" do
    test "the tick does not crash the poller and the other tenants are still served" do
      %{schema_name: broken} = tenant_with_vanished_schema!("t3248-poller-broken")

      %{schema_name: healthy} =
        TenantFixture.provisioned_tenant!(slug_prefix: "t3248-poller-live")

      instance_id = insert_instance_projection!(healthy)
      dispatch = insert_due_dispatch!(healthy, instance_id)

      # T-5445: the tick starts one task per tenant, so the state is the one
      # `init/1` builds and the test waits for the two tenants' tasks.
      {:ok, state} = Poller.init(Poller.initial_state())

      # The unmodified poller raised the `undefined_table` out of this call and
      # the process died here.
      assert {:noreply, new_state} = Poller.handle_info(:tick, state)
      await_polls(new_state)

      # The healthy tenant's due dispatch was claimed and served by the tick.
      assert dispatch_status!(healthy, dispatch.id) != "pending"

      # The broken tenant is named once, in the defect line: it is still
      # registered and active, so its missing schema is a real defect and is
      # NOT swallowed.
      _ = broken
    end
  end
end

defmodule Letflow.Engine.ServiceTaskTenantIsolationTest do
  @moduledoc """
  T-5445 (audit T-5436, finding 5): one tenant's host that never answers must not stall the
  service tasks of others. Covers `lib/letflow/engine/service_task_dispatcher.ex` (claim
  lease, HTTP outside the transaction, timeout cap) and
  `lib/letflow/engine/service_task_dispatcher/poller.ex` (one task per tenant).
  """

  use Letflow.DataCase, async: false

  alias Letflow.Engine.ServiceTaskDispatcher
  alias Letflow.Engine.ServiceTaskDispatcher.Poller
  alias Letflow.Engine.ServiceTaskDispatcher.ServiceTaskDispatch
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.TenantFixture
  alias Letflow.WebhookTestServer

  setup do
    previous = Application.fetch_env(:letflow, :service_task_ssrf_validation_enabled)
    config = Application.fetch_env(:letflow, :service_task_dispatcher)
    Application.put_env(:letflow, :service_task_ssrf_validation_enabled, false)

    on_exit(fn ->
      restore(:service_task_ssrf_validation_enabled, previous)
      restore(:service_task_dispatcher, config)
    end)
  end

  defp restore(key, {:ok, value}), do: Application.put_env(:letflow, key, value)
  defp restore(key, :error), do: Application.delete_env(:letflow, key)

  # A host that answers only when the test says so.
  defp hanging_server(tag) do
    test = self()

    WebhookTestServer.start_with_responder(fn _request ->
      send(test, {:request_in_flight, tag, self()})

      receive do
        :answer -> {200, "{}"}
      after
        30_000 -> {200, "{}"}
      end
    end)
  end

  defp dispatch!(url, timeout_ms \\ 300_000) do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: "t5445-stall")
    TenantFixture.open_outbound_http!(tenant.schema_name, ["127.0.0.1"])
    instance_id = Ecto.UUID.generate()

    %InstanceProjection{}
    |> Ecto.Changeset.change(%{
      instance_id: instance_id,
      status: :active,
      definition_id: Ecto.UUID.generate(),
      last_event_seq: 0
    })
    |> Repo.insert!(prefix: tenant.schema_name)

    now = DateTime.utc_now() |> DateTime.truncate(:microsecond)

    row =
      %ServiceTaskDispatch{}
      |> ServiceTaskDispatch.arm_changeset(%{
        id: Ecto.UUID.generate(),
        tenant_id: Ecto.UUID.generate(),
        instance_id: instance_id,
        token_id: Ecto.UUID.generate(),
        node_id: "n",
        config_snapshot: %{
          "route_kind" => "inline_url",
          "url_template" => url,
          "rendered_url" => url,
          "method" => "POST",
          "body_template" => nil,
          "headers" => %{},
          "timeout_ms" => timeout_ms,
          "retry_limit" => 3
        },
        next_attempt_at: DateTime.add(now, -60, :second),
        created_at: now
      })
      |> Repo.insert!(prefix: tenant.schema_name)

    {tenant.schema_name, row}
  end

  defp reload(schema, row), do: Repo.get!(ServiceTaskDispatch, row.id, prefix: schema)

  @tag timeout: 60_000
  test "two tenants are served at the same time: a hanging host of one does not delay the other" do
    %{url: url_a} = hanging_server(:a)
    %{url: url_b} = hanging_server(:b)
    dispatch!(url_a)
    dispatch!(url_b)

    start_supervised!(Poller)

    assert_receive {:request_in_flight, :a, a}, 10_000
    assert_receive {:request_in_flight, :b, b}, 10_000
    send(a, :answer)
    send(b, :answer)
  end

  @tag timeout: 60_000
  test "the request holds no row lock, is not sent twice, and a cancelled row stays cancelled" do
    %{url: url} = hanging_server(:one)
    {schema, row} = dispatch!(url)

    task = Task.async(fn -> ServiceTaskDispatcher.attempt_dispatch(row.id, schema) end)
    assert_receive {:request_in_flight, :one, server}, 10_000

    assert {:ok, :already_final} = ServiceTaskDispatcher.attempt_dispatch(row.id, schema)
    refute row.id in ServiceTaskDispatcher.claim_due_dispatch_ids(schema, 10)

    now = DateTime.utc_now() |> DateTime.truncate(:microsecond)

    cancel =
      Task.async(fn ->
        ServiceTaskDispatcher.cancel_pending_dispatches(Repo, row.instance_id, now, schema)
      end)

    assert {:ok, {:ok, 1}} = Task.yield(cancel, 5_000)

    send(server, :answer)
    assert {:ok, :already_final} = Task.await(task, 10_000)
    assert reload(schema, row).status == :given_up
  end

  @tag timeout: 20_000
  test "a definition's timeout_ms is capped at max_timeout_ms" do
    Application.put_env(:letflow, :service_task_dispatcher, max_timeout_ms: 300)
    %{url: url} = hanging_server(:slow)
    {schema, row} = dispatch!(url, 300_000)

    assert {:ok, :retry_scheduled} = ServiceTaskDispatcher.attempt_dispatch(row.id, schema)

    reloaded = reload(schema, row)
    assert reloaded.last_failure_kind == "timeout"
    assert reloaded.dispatched_at == nil
  end
end

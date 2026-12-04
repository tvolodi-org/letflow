defmodule Letflow.Engine.ProcessMetricsTest do
  @moduledoc """
  P-01: cycle time per process (median, p90, count; day/week buckets; 30-day window)
  and its read route `GET /process-metrics/cycle-time`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query
  import Plug.Conn
  import Plug.Test

  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine.ProcessMetrics
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.TenantFixture

  @now ~U[2026-12-03 12:00:00.000000Z]
  @opts Letflow.Routers.ProcessMetrics.init([])

  defp definition!(schema, name) do
    graph = %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [%{"id" => "e1", "source" => "start", "target" => "end"}]
    }

    %ProcessDefinition{}
    |> ProcessDefinition.create_changeset(%{
      name: name,
      version: "1.0.0",
      graph: graph,
      created_by: Ecto.UUID.generate()
    })
    |> Repo.insert!(prefix: schema)
  end

  # status/started_at/completed_at are engine-owned: set them directly.
  defp instance!(schema, def, status, started, completed) do
    id = Ecto.UUID.generate()

    %InstanceProjection{}
    |> InstanceProjection.insert_changeset(%{
      instance_id: id,
      status: :active,
      definition_id: def.id
    })
    |> Repo.insert!(prefix: schema)

    from(p in InstanceProjection, where: p.instance_id == ^id)
    |> Repo.update_all([set: [status: status, started_at: started, completed_at: completed]],
      prefix: schema
    )

    id
  end

  defp seed(schema, def, status, hours_ago, duration_s) do
    done = DateTime.add(@now, -hours_ago * 3600, :second)
    instance!(schema, def, status, DateTime.add(done, -duration_s, :second), done)
  end

  defp get(tenant, query) do
    conn(:get, "/cycle-time" <> query)
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant.tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:scoped_opts, prefix: tenant.schema_name)
    |> assign(:trace_id, "t")
    |> Letflow.Routers.ProcessMetrics.call(@opts)
  end

  setup do
    {:ok, tenant: TenantFixture.provisioned_tenant!(slug_prefix: "pm-cycle")}
  end

  test "median, p90 and count per process and day; only completed in window", %{tenant: t} do
    s = t.schema_name
    d = definition!(s, "order")
    other = definition!(s, "audit")
    for sec <- [10, 20, 30, 40, 100], do: seed(s, d, :completed, 1, sec)
    seed(s, d, :cancelled, 1, 999)
    seed(s, d, :completed, 24 * 40, 999)
    seed(s, other, :completed, 1, 60)

    assert {:ok, rows} = ProcessMetrics.cycle_times(prefix: s, now: @now)
    assert [a, o] = rows
    assert a.process == "audit" and a.count == 1 and a.median_seconds == 60.0
    assert o.process == "order" and o.count == 5
    assert o.median_seconds == 30.0
    assert o.p90_seconds == 76.0
  end

  test "week bucket merges days; invalid args are refused", %{tenant: t} do
    s = t.schema_name
    d = definition!(s, "order")
    seed(s, d, :completed, 1, 10)
    seed(s, d, :completed, 25, 30)
    assert {:ok, days} = ProcessMetrics.cycle_times(prefix: s, now: @now)
    assert length(days) == 2
    assert {:ok, [w]} = ProcessMetrics.cycle_times(prefix: s, now: @now, bucket: :week)
    assert w.count == 2 and w.median_seconds == 20.0

    assert {:error, :invalid_days} = ProcessMetrics.cycle_times(prefix: s, days: 0)
    assert {:error, :invalid_days} = ProcessMetrics.cycle_times(prefix: s, days: 400)
    assert {:error, :invalid_bucket} = ProcessMetrics.cycle_times(prefix: s, bucket: :year)
    assert {:error, :invalid_schema_name} = ProcessMetrics.cycle_times(prefix: "public; x")
  end

  test "route: 200 shape, 400 on bad params, never another tenant's rows", %{tenant: t} do
    other = TenantFixture.provisioned_tenant!(slug_prefix: "pm-other")
    d = definition!(other.schema_name, "foreign")
    seed(other.schema_name, d, :completed, 1, 10)
    mine = definition!(t.schema_name, "mine")
    done = DateTime.utc_now()
    instance!(t.schema_name, mine, :completed, DateTime.add(done, -90, :second), done)

    resp = get(t, "?bucket=week&days=7&tenant_id=#{other.tenant_id}")
    assert resp.status == 200
    body = Jason.decode!(resp.resp_body)
    assert %{"days" => 7, "bucket" => "week", "items" => [item]} = body
    assert item["process"] == "mine" and item["count"] == 1
    assert item["median_seconds"] == 90.0

    assert get(t, "?days=abc").status == 400
    assert get(t, "?bucket=hour").status == 400
  end

  for bytes <- [7, 100_000] do
    @tag timeout: 5_000
    test "route refuses #{bytes}-byte days within five seconds", %{tenant: t} do
      # Leading zeroes keep the numeric value valid: only the byte cap refuses it.
      value = String.duplicate("0", unquote(bytes) - 1) <> "1"
      resp = get(t, "?days=" <> value)
      assert resp.status == 400
      assert [type] = get_resp_header(resp, "content-type")
      assert type =~ "application/problem+json"
      assert %{"status" => 400, "detail" => "invalid days"} = Jason.decode!(resp.resp_body)
    end
  end
end

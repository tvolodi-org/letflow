defmodule Letflow.Routers.RecordTriggerOutboxTest do
  @moduledoc """
  REQ-638 slice T-5 part B (GH #3561, decision 0067 D2/D7): the `/record-trigger-outbox` routes
  (`Letflow.Routers.RecordTriggerOutbox` over `Letflow.RecordTriggers.DeadRows`). F: the flag;
  L: the list; C: the count; Q: the requeue and its refusals; E: the loop closed by a later tick;
  P: permission; X: INV-1/INV-10 cross-tenant negative tests. Every request goes through the real
  router with a real token.

  `async: false`: tenant provisioning, the platform tenant pin and application env.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Audit.Entry, as: AuditEntry
  alias Letflow.Dlq.Entry, as: DlqEntry
  alias Letflow.Obs.AlertTriggerState
  alias Letflow.RecordTriggers.OutboxRow
  alias Letflow.RecordTriggers.Worker
  alias Letflow.RecordTriggerRunFixture, as: R
  alias Letflow.Support.PlatformTenantFixture, as: Fixture
  alias Letflow.Support.ScriptPolicyFixture, as: P
  alias Letflow.Support.ScriptTaskFixture, as: F

  @base "/api/v1/record-trigger-outbox"
  @admin ["TENANT_ADMIN"]
  @marker "uniq-marker-7f3a91"
  @item_keys ~w(attempt claimed_at depth dlq_entry_id done_at entity_type event id last_code
                occurred_at record_id script_key script_version source_seq)

  setup do
    tenants = Fixture.three_tenants!()
    Fixture.pin!(tenants.p.tenant_id)
    R.put_env(:record_triggers_enabled, true)
    R.put_env(:scripts_test_hooks, true)
    R.put_env(:record_trigger_script_runner, R.StubRunner)

    [a, b] =
      for fixture <- [tenants.a, tenants.b] do
        F.with_hmac!(fixture)
        schema = fixture.schema_name
        {:ok, _seeded} = Letflow.Entities.EventTypes.seed!(schema)
        P.active_definition!(schema, R.type_a(), ["label", "note", "cid"])
        P.active_definition!(schema, R.type_b(), ["label", "cid"])

        record =
          R.record!(schema, R.type_a(), %{"label" => @marker, "note" => "N1", "cid" => "c1"})

        Map.merge(fixture, %{record: record, rule: R.publish!(schema)})
      end

    {:ok, a: a, b: b, p: tenants.p}
  end

  # ── helpers ────────────────────────────────────────────────────────────────

  defp request(method, path, fixture, roles \\ @admin, body \\ nil) do
    token = Fixture.mint_token!(fixture, roles)

    method
    |> Fixture.api_conn(path, token, fixture.tenant.slug, body)
    |> Fixture.dispatch_api()
  end

  defp json(conn), do: Jason.decode!(conn.resp_body)
  defp shape(conn), do: {conn.status, Map.delete(json(conn), "trace_id")}

  defp requeue(fixture, id, roles \\ @admin),
    do: request(:post, "#{@base}/#{id}/requeue", fixture, roles)

  defp dead!(fixture, attrs \\ []) do
    R.reply({:error, :script_error, %{}})
    row = R.claimed_row!(fixture.schema_name, fixture.rule, fixture.record, attrs)
    :dead = Worker.run_row(row, fixture.schema_name)
    row.id
  end

  # Claimed and put back, due far in the future so a later claim takes the newer row.
  defp pending!(fixture) do
    row = R.claimed_row!(fixture.schema_name, fixture.rule, fixture.record)

    set(fixture, row.id,
      status: :pending,
      next_attempt_at: DateTime.add(DateTime.utc_now(), 3600, :second)
    )

    row.id
  end

  defp set(fixture, id, changes) do
    {1, _} =
      Repo.update_all(from(r in OutboxRow, where: r.id == ^id), [set: changes],
        prefix: fixture.schema_name
      )
  end

  defp row(fixture, id), do: R.fetch(fixture.schema_name, id)

  defp entries(fixture, id),
    do:
      Repo.all(from(e in DlqEntry, where: e.reference_id == ^id, order_by: e.retry_count),
        prefix: fixture.schema_name
      )

  defp requeue_audits(fixture),
    do:
      Repo.all(from(e in AuditEntry, where: e.action == "record_trigger.requeue"),
        prefix: fixture.schema_name
      )

  # Everything a refused requeue must leave alone.
  defp state(fixture),
    do:
      {Repo.all(from(r in OutboxRow, order_by: r.id), prefix: fixture.schema_name),
       Repo.all(from(e in DlqEntry, order_by: e.id), prefix: fixture.schema_name),
       Repo.all(
         from(e in AuditEntry, where: like(e.action, "record_trigger%"), order_by: e.id),
         prefix: fixture.schema_name
       )}

  defp armed?(fixture),
    do: Repo.get(AlertTriggerState, "record_trigger_dead", prefix: fixture.schema_name).is_armed

  defp walk(fixture, query, acc) do
    conn = request(:get, "#{@base}?#{URI.encode_query(query)}", fixture)
    assert conn.status == 200, conn.resp_body
    %{"items" => items, "next_cursor" => next} = json(conn)
    acc = acc ++ Enum.map(items, & &1["id"])
    if next, do: walk(fixture, Map.put(query, "cursor", next), acc), else: acc
  end

  # ── F: the flag ────────────────────────────────────────────────────────────

  test "F1 flag off: the three routes answer as an unknown route and change nothing", %{a: a} do
    id = dead!(a)
    unknown = request(:get, @base <> "-nope", a)
    assert unknown.status == 404
    before = state(a)
    R.put_env(:record_triggers_enabled, false)

    for {method, path} <- [
          {:get, @base},
          {:get, @base <> "/count"},
          {:post, "#{@base}/#{id}/requeue"}
        ],
        roles <- [@admin, ["TASK_WORKER"]] do
      assert shape(request(method, path, a, roles)) == shape(unknown)
    end

    assert state(a) == before
  end

  # ── L, C: list and count ───────────────────────────────────────────────────

  test "L1 the list holds only dead rows, newest first, with exactly the allowlist", %{a: a} do
    now = DateTime.utc_now()
    old = dead!(a, occurred_at: DateTime.add(now, -300, :second))
    new = dead!(a, occurred_at: DateTime.add(now, -100, :second))
    mid = dead!(a, occurred_at: DateTime.add(now, -200, :second))
    pending = pending!(a)
    done = pending!(a)
    set(a, done, status: :done)
    running = R.claimed_row!(a.schema_name, a.rule, a.record).id

    conn = request(:get, @base, a)
    assert conn.status == 200, conn.resp_body
    %{"items" => items, "next_cursor" => nil} = json(conn)
    assert Enum.map(items, & &1["id"]) == [new, mid, old]
    refute Enum.any?([pending, done, running], &String.contains?(conn.resp_body, &1))

    for item <- items do
      assert item |> Map.keys() |> Enum.sort() == Enum.sort(@item_keys)
      assert item["last_code"] == "script_error"
      assert item["dlq_entry_id"] == hd(entries(a, item["id"])).id
    end

    refute conn.resp_body =~ @marker
    refute conn.resp_body =~ a.rule.sha256
    refute conn.resp_body =~ "actor_id"
  end

  test "L2/C1 cursor paging visits every dead row once and the count equals the total", %{a: a} do
    ids = for _ <- 1..3, do: dead!(a)
    pending!(a)
    pending!(a)

    seen = walk(a, %{"page_size" => "2"}, [])
    assert Enum.sort(seen) == Enum.sort(ids)

    conn = request(:get, @base <> "/count", a)
    assert conn.status == 200
    assert json(conn) == %{"count" => 3}
  end

  test "L3 bad page_size and cursor values are 400, never 500", %{a: a} do
    for {query, detail} <- [
          {"page_size=abc", "invalid page_size"},
          {"page_size=100000", "page_size out of range"},
          {"page_size[]=1", "invalid page_size"},
          {"cursor=nonsense", "invalid cursor"},
          {"cursor[]=1", "invalid cursor"}
        ] do
      conn = request(:get, "#{@base}?#{query}", a)
      assert {conn.status, json(conn)["detail"]} == {400, detail}, query
    end
  end

  # ── Q: requeue ─────────────────────────────────────────────────────────────

  test "Q1 a requeue resets the row, moves its DLQ entry, audits, and dispatches nothing", %{
    a: a
  } do
    id = dead!(a)
    assert_received {:stub_run, _, _, _, _}
    refute armed?(a)
    before = row(a, id)

    conn = requeue(a, id)
    assert conn.status == 200, conn.resp_body
    assert json(conn) == %{"id" => id, "status" => "pending", "attempt" => 0}

    stored = row(a, id)
    assert {stored.status, stored.attempt, stored.last_code} == {:pending, 0, "script_error"}
    assert stored.claimed_at == nil and stored.lease_expires_at == nil
    assert DateTime.compare(stored.next_attempt_at, before.next_attempt_at) == :gt
    assert stored.script_sha256 == before.script_sha256

    assert [%{status: :retrying, retry_count: 1}] = entries(a, id)

    assert [audit] = requeue_audits(a)
    assert audit.actor_id
    assert audit.resource_id == id
    assert audit.before_state["last_code"] == "script_error"

    refute_received {:stub_run, _, _, _, _}
    assert armed?(a)
  end

  test "Q2 rows that are not dead answer 409 not_dead and change nothing", %{a: a} do
    twice = dead!(a)
    assert requeue(a, twice).status == 200
    set(a, twice, next_attempt_at: DateTime.add(DateTime.utc_now(), 3600, :second))
    done = pending!(a)
    set(a, done, status: :done)
    pending = pending!(a)
    running = R.claimed_row!(a.schema_name, a.rule, a.record).id
    before = state(a)

    for id <- [twice, done, pending, running] do
      conn = requeue(a, id)
      assert {conn.status, json(conn)["detail"]} == {409, "not_dead"}, conn.resp_body
    end

    assert state(a) == before
  end

  test "Q3 an unknown id and an id that is not a uuid answer the same 404", %{a: a} do
    dead!(a)
    before = state(a)
    unknown = requeue(a, Ecto.UUID.generate())
    assert unknown.status == 404
    assert shape(requeue(a, "not-a-uuid")) == shape(unknown)
    assert state(a) == before
  end

  test "Q4 the alert stays fired while another dead row remains", %{a: a} do
    first = dead!(a)
    second = dead!(a)
    assert requeue(a, first).status == 200
    refute armed?(a)
    assert requeue(a, second).status == 200
    assert armed?(a)
  end

  test "Q5 a DLQ entry the operator closed does not block the requeue", %{a: a} do
    id = dead!(a)
    [entry] = entries(a, id)
    {:ok, _} = Letflow.Dlq.discard(entry.id, prefix: a.schema_name)

    assert requeue(a, id).status == 200
    assert row(a, id).status == :pending
    assert [%{status: :discarded, retry_count: 0}] = entries(a, id)
  end

  # ── E: the loop closed ─────────────────────────────────────────────────────

  test "E1 a requeued row runs on the next tick, once, and its attempt count grows", %{a: a} do
    id = dead!(a)
    assert json(request(:get, @base <> "/count", a)) == %{"count" => 1}
    assert [%{"id" => ^id}] = json(request(:get, @base, a))["items"]
    assert requeue(a, id).status == 200
    assert json(request(:get, @base <> "/count", a)) == %{"count" => 0}

    R.reply(
      R.ok(%{
        "writes" => [
          %{"entity_type" => R.type_b(), "mode" => "create", "fields" => %{"label" => "made"}}
        ]
      })
    )

    {summary, _} = Worker.run_tick([a.schema_name], 0)
    assert summary.done == 1
    assert {row(a, id).status, row(a, id).attempt} == {:done, 1}
    assert R.count(a.schema_name, R.type_b()) == 1

    {again, _} = Worker.run_tick([a.schema_name], 0)
    assert again.claimed == 0
    assert R.count(a.schema_name, R.type_b()) == 1
  end

  test "E2 a late worker of the older attempt writes nothing after a requeue", %{a: a} do
    R.reply({:error, :script_error, %{}})
    older = R.claimed_row!(a.schema_name, a.rule, a.record)
    :dead = Worker.run_row(older, a.schema_name)
    assert requeue(a, older.id).status == 200
    before = state(a)

    assert Worker.run_row(older, a.schema_name) == :stale
    assert state(a) == before
  end

  test "E3 a version revoked after the death ends dead again with a second entry", %{a: a} do
    id = dead!(a)
    F.revoke_raw!(a.schema_name, a.rule)
    assert requeue(a, id).status == 200

    {summary, _} = Worker.run_tick([a.schema_name], 0)
    assert summary.dead == 1
    assert row(a, id).last_code == "script_revoked"

    assert [%{status: :pending, reason: "script_revoked"} = newest, %{status: :retrying}] =
             entries(a, id)

    assert [%{"dlq_entry_id" => shown}] = json(request(:get, @base, a))["items"]
    assert shown == newest.id
  end

  # ── P: permission ──────────────────────────────────────────────────────────

  test "P1 only a holder of :ScriptsPublish may list, count or requeue", %{a: a} do
    id = dead!(a)
    before = state(a)

    for role <- ~w(PROCESS_DESIGNER TASK_WORKER PROCESS_OPERATOR TENANT_AUDITOR),
        {method, path} <- [
          {:get, @base},
          {:get, @base <> "/count"},
          {:post, "#{@base}/#{id}/requeue"}
        ] do
      assert request(method, path, a, [role]).status == 403, "#{role} #{method} #{path}"
    end

    assert state(a) == before
  end

  # ── X: cross-tenant ────────────────────────────────────────────────────────

  test "X1 each tenant reads its own rows only and a foreign id is a 404", %{a: a, b: b} do
    own = dead!(a)
    foreign = dead!(b)
    dead!(b)
    before_b = state(b)
    # a tenant identifier in the query or body is ignored
    hint = URI.encode_query(%{"tenant_id" => b.tenant_id})

    conn = request(:get, "#{@base}?#{hint}", a)
    assert [%{"id" => ^own}] = json(conn)["items"]
    assert json(request(:get, "#{@base}/count?#{hint}", a)) == %{"count" => 1}

    unknown = requeue(a, Ecto.UUID.generate())
    body = %{"tenant_id" => b.tenant_id}
    conn = request(:post, "#{@base}/#{foreign}/requeue?#{hint}", a, @admin, body)
    assert shape(conn) == shape(unknown)
    assert conn.status == 404
    assert state(b) == before_b
    assert row(a, own).status == :dead
  end
end

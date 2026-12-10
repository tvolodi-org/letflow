defmodule Letflow.Release.CachedPlansTest do
  @moduledoc """
  T-3442, the R6 probe: where does a write of a session HELD across the swap of ONE tenant
  schema land? Scratch database only. A held session is a one-connection `Letflow.Repo` (named
  prepared statements); the swap (A: drop, B: rename aside) runs on a plain connection.
  """

  use Letflow.DataCase, async: false

  import ExUnit.CaptureIO
  import ExUnit.CaptureLog

  alias Letflow.PlatformTenant
  alias Letflow.Release
  alias Letflow.TenantProvisioning

  @moduletag timeout: 120_000

  @runbook Path.expand("../../../docs/runbooks/backup-restore.md", __DIR__)

  setup do
    database = "letflow_probe_t3442_#{unique()}"
    sql!(connect!("postgres"), "CREATE DATABASE #{database}")

    on_exit(fn ->
      sql!(connect!("postgres"), "DROP DATABASE IF EXISTS #{database} WITH (FORCE)")
    end)

    swapper = connect!(database)

    sql!(swapper, """
    CREATE TABLE public.tenant_schemas (
      id uuid, tenant_id uuid, schema_name text, migrations_applied_at timestamp,
      migration_replay_failed_at timestamp, migration_replay_failure_code text,
      paused_at timestamp, outbound_held_at timestamp, provisioned_at timestamp)
    """)

    [schema, other] = [tenant_schema!(swapper), tenant_schema!(swapper)]
    %{database: database, swapper: swapper, schema: schema, other: other}
  end

  defp unique,
    do: "#{System.get_env("MIX_TEST_PARTITION")}_#{System.unique_integer([:positive])}"

  defp connect!(database) do
    opts = Keyword.take(Repo.config(), [:hostname, :port, :username, :password])
    {:ok, conn} = Postgrex.start_link(Keyword.put(opts, :database, database))
    conn
  end

  defp sql!(conn, statement, params \\ []), do: Postgrex.query!(conn, statement, params)

  defp tenant_schema!(conn) do
    tenant_id = Ecto.UUID.generate()
    {:ok, schema} = TenantProvisioning.schema_name_for_tenant(tenant_id)
    insert = "INSERT INTO public.tenant_schemas (id, tenant_id, schema_name) VALUES ($1, $2, $3)"
    sql!(conn, insert, [Ecto.UUID.bingenerate(), Ecto.UUID.dump!(tenant_id), schema])
    sql!(conn, ~s(CREATE SCHEMA "#{schema}"))
    sql!(conn, ~s|CREATE TABLE "#{schema}".events (note text)|)
    schema
  end

  # A `Letflow.Repo` of exactly ONE connection on the scratch database.
  defp pool!(database, extra \\ []) do
    opts = [name: nil, database: database, pool: DBConnection.ConnectionPool, pool_size: 1]
    {:ok, pid} = Repo.start_link(opts ++ [log: false] ++ extra)
    Process.unlink(pid)
    on_exit(fn -> if Process.alive?(pid), do: Supervisor.stop(pid) end)
    pid
  end

  defp on_pool(pool, fun) do
    previous = Repo.put_dynamic_repo(pool)

    try do
      fun.()
    after
      Repo.put_dynamic_repo(previous)
    end
  end

  defp write(schema, note), do: Repo.insert_all("events", [%{note: note}], prefix: schema)

  defp read(schema) do
    import Ecto.Query, only: [from: 2]
    Repo.all(from(e in "events", select: e.note, order_by: e.note), prefix: schema)
  end

  defp backend_pid, do: hd(hd(Repo.query!("SELECT pg_backend_pid()").rows))

  defp notes(conn, schema),
    do: List.flatten(sql!(conn, ~s(SELECT note FROM "#{schema}".events ORDER BY note)).rows)

  defp aside(schema), do: "aside_20261201_" <> schema

  # The swap in ONE transaction. `:a` drops, `:b` renames aside; `:lock` is the runbook's
  # own lock statement; `during` runs before the COMMIT.
  defp swap(conn, schema, variant, opts \\ []) do
    Postgrex.transaction(conn, fn tx ->
      sql!(tx, "SET LOCAL lock_timeout = '500ms'")
      if opts[:lock], do: run!(tx, lock_statement(schema))

      case variant do
        :a -> run!(tx, ~s(DROP SCHEMA "#{schema}" CASCADE))
        :b -> run!(tx, ~s(ALTER SCHEMA "#{schema}" RENAME TO "#{aside(schema)}"))
      end

      run!(tx, ~s(CREATE SCHEMA "#{schema}"))
      run!(tx, ~s|CREATE TABLE "#{schema}".events (note text)|)
      Keyword.get(opts, :during, fn -> :ok end).()
    end)
  end

  defp run!(tx, sql) do
    case Postgrex.query(tx, sql, []) do
      {:ok, _} -> :ok
      {:error, error} -> Postgrex.rollback(tx, error.postgres.code)
    end
  end

  defp lock_statement(schema) do
    [_, block] = Regex.run(~r/^ +(DO \$\$.*\$\$;)$/m, File.read!(@runbook))
    String.replace(block, "tenant_<id>", schema)
  end

  # A session in another process that writes inside an OPEN transaction, waits for `:go`,
  # writes again and commits. It reports what became of the second write.
  defp open_transaction(pool, schema) do
    parent = self()

    task =
      Task.async(fn ->
        Repo.put_dynamic_repo(pool)

        try do
          Repo.transaction(fn ->
            Repo.query!("SET LOCAL plan_cache_mode = force_generic_plan")
            write(schema, "tx-before")
            send(parent, {:held, self()})

            receive do
              :go -> write(schema, "tx-after")
            end
          end)
        rescue
          error in [DBConnection.ConnectionError, Postgrex.Error] ->
            {:refused, error.__struct__}
        end
      end)

    task_pid = task.pid
    assert_receive {:held, ^task_pid}, 10_000
    task
  end

  defp finish(task) do
    send(task.pid, :go)
    Task.await(task, 20_000)
  end

  for {id, variant, mode} <- [
        {"R6-A1", :a, "force_generic_plan"},
        {"R6-B1c", :b, "force_custom_plan"},
        {"R6-B1g", :b, "force_generic_plan"}
      ] do
    test "#{id} (#{variant}, #{mode}): the idle held session uses the new schema", ctx do
      on_pool(pool!(ctx.database), fn ->
        Repo.query!("SET plan_cache_mode = #{unquote(mode)}")
        session = backend_pid()
        for _ <- 1..6, do: write(ctx.schema, "before")
        assert length(read(ctx.schema)) == 6

        held = "SELECT count(*) FROM pg_prepared_statements WHERE strpos(statement, $1) > 0"
        assert hd(hd(Repo.query!(held, [ctx.schema]).rows)) >= 2

        assert {:ok, :ok} = swap(ctx.swapper, ctx.schema, unquote(variant))

        assert read(ctx.schema) == []
        write(ctx.schema, "after")
        assert read(ctx.schema) == ["after"]
        assert backend_pid() == session
      end)

      assert notes(ctx.swapper, ctx.schema) == ["after"]

      if unquote(variant) == :b,
        do: assert(notes(ctx.swapper, aside(ctx.schema)) == List.duplicate("before", 6))
    end
  end

  test "R6-A2/B2 open transaction: the DROP waits for it; the rename does not, it writes ASIDE",
       ctx do
    pool = pool!(ctx.database)
    task = open_transaction(pool, ctx.schema)
    assert {:error, :lock_not_available} = swap(ctx.swapper, ctx.schema, :a)
    assert {:ok, _} = finish(task)
    task = open_transaction(pool, ctx.schema)
    assert {:ok, :ok} = swap(ctx.swapper, ctx.schema, :b)
    assert {:ok, _} = finish(task)

    # Where the SECOND write of an open transaction lands depends on whether its cached plan
    # was invalidated before it ran (a catch-up of the invalidation queue, which a loaded
    # host triggers at any time): the old tables when the plan survives, the new ones when it
    # is re-planned by name. The stable part of the probe: the rename never waited for the
    # transaction, every "tx-before" write went ASIDE, and no write was lost.
    fresh = notes(ctx.swapper, ctx.schema)
    asided = notes(ctx.swapper, aside(ctx.schema))
    assert fresh in [[], ["tx-after"]]
    assert length(asided) + length(fresh) == 4
    assert Enum.count(asided, &(&1 == "tx-before")) == 2
  end

  test "R6-B3 drop_cached_plans ends the stale session only; its next write is new", ctx do
    stale = pool!(ctx.database)
    bystander = pool!(ctx.database)
    stale_pid = on_pool(stale, &backend_pid/0)
    bystander_pid = on_pool(bystander, &backend_pid/0)

    stale_task = open_transaction(stale, ctx.schema)
    other_task = open_transaction(bystander, ctx.other)

    assert {:ok, :ok} = swap(ctx.swapper, ctx.schema, :b)

    {{result, output, stale_result}, _log} =
      with_log(fn ->
        {result, output} =
          with_io(fn -> on_pool(pool!(ctx.database), fn -> drop(ctx.schema) end) end)

        {result, output, finish(stale_task)}
      end)

    assert result ==
             {:ok, %{schema_name: ctx.schema, aside_schemas: 1, terminated: 1, remaining: 0}}

    assert output ==
             "TENANT_PLANS schema=#{ctx.schema} aside_schemas=1 terminated=1 remaining=0\n"

    assert match?({:refused, _}, stale_result) or match?({:error, _}, stale_result)

    # Another tenant's open transaction was not touched.
    assert {:ok, _} = finish(other_task)
    assert on_pool(bystander, &backend_pid/0) == bystander_pid
    assert notes(ctx.swapper, ctx.other) == ["tx-after", "tx-before"]

    # The pool reconnected by itself, and nothing reached the aside tables.
    on_pool(stale, fn ->
      write(ctx.schema, "after")
      assert backend_pid() != stale_pid
    end)

    assert notes(ctx.swapper, ctx.schema) == ["after"]
    assert notes(ctx.swapper, aside(ctx.schema)) == []
  end

  test "R6-B4 a swap that locks the tables first leaves no stale writer", ctx do
    held = pool!(ctx.database)
    task = open_transaction(held, ctx.schema)

    assert {:error, :lock_not_available} = swap(ctx.swapper, ctx.schema, :b, lock: true)
    assert {:ok, _} = finish(task)

    writer = pool!(ctx.database)

    session =
      on_pool(writer, fn ->
        write(ctx.schema, "before")
        backend_pid()
      end)

    # Sent while the swap holds the locks; it commits only once the writer is seen waiting.
    during = fn ->
      sent = Task.async(fn -> on_pool(writer, fn -> write(ctx.schema, "during") end) end)
      wait_until_blocked(connect!("postgres"), session, 200)
      sent
    end

    assert {:ok, sent} = swap(ctx.swapper, ctx.schema, :b, lock: true, during: during)
    assert {1, nil} = Task.await(sent, 10_000)

    assert notes(ctx.swapper, ctx.schema) == ["during"]
    assert notes(ctx.swapper, aside(ctx.schema)) == ["before", "tx-after", "tx-before"]
  end

  # Bounded wait (200 x 25 ms) until the session waits for a lock, seen from a third connection.
  defp wait_until_blocked(observer, session, tries) do
    assert tries > 0, "the writer never waited for the swap's lock"
    blocked = "SELECT 1 FROM pg_locks WHERE pid = $1 AND NOT granted"

    if sql!(observer, blocked, [session]).rows == [] do
      receive do
      after
        25 -> wait_until_blocked(observer, session, tries - 1)
      end
    end
  end

  defp drop(schema), do: Release.drop_cached_plans(schema, start: false, halt: false)

  test "drop_cached_plans: refusals; with no aside schema (variant A) ends no session", ctx do
    previous = Application.get_env(:letflow, PlatformTenant)
    on_exit(fn -> Application.put_env(:letflow, PlatformTenant, previous || []) end)
    {:ok, platform_id} = TenantProvisioning.tenant_id_for_schema_name(ctx.other)
    Application.put_env(:letflow, PlatformTenant, tenant_id: platform_id)

    on_pool(pool!(ctx.database), fn ->
      for name <- ["public", "tenant_" <> String.duplicate("0", 32), aside(ctx.schema), nil] do
        assert capture_io(fn -> assert drop(name) == {:error, :not_in_registry} end) ==
                 "ERROR not_in_registry\n"
      end

      capture_io(fn -> assert drop(ctx.other) == {:error, :platform_tenant_protected} end)
    end)

    task = open_transaction(pool!(ctx.database), ctx.schema)

    capture_io(fn ->
      assert {:ok, %{aside_schemas: 0, terminated: 0, remaining: 0}} =
               on_pool(pool!(ctx.database), fn -> drop(ctx.schema) end)
    end)

    assert {:ok, _} = finish(task)
  end

  test "drop_cached_plans: a session of another role is reported as remaining", ctx do
    role = "probe_t3442_#{unique()}"
    sql!(ctx.swapper, "CREATE ROLE #{role} LOGIN PASSWORD 'probe'")
    sql!(ctx.swapper, "GRANT SELECT ON public.tenant_schemas TO #{role}")

    on_exit(fn ->
      conn = connect!(ctx.database)
      sql!(conn, "DROP OWNED BY #{role}")
      sql!(conn, "DROP ROLE #{role}")
    end)

    app = pool!(ctx.database, username: role, password: "probe")
    task = open_transaction(pool!(ctx.database), ctx.schema)
    assert {:ok, :ok} = swap(ctx.swapper, ctx.schema, :b)

    output =
      capture_io(fn ->
        assert on_pool(app, fn -> drop(ctx.schema) end) == {:error, :stale_sessions_remain}
      end)

    assert output =~ "aside_schemas=1 terminated=0 remaining=1\nERROR stale_sessions_remain\n"
    assert {:ok, _} = finish(task)
  end
end

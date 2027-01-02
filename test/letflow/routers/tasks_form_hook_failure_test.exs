defmodule Letflow.Routers.TasksFormHookFailureTest do
  @moduledoc """
  REQ-632 / GH #3524 (decision 0067 D5 + D8, slice F-4 part A): `POST /tasks/:id/complete` through
  the full `Letflow.Router` pipeline with a real API token. Every D5 row that gives no verdict
  answers HTTP 503 `service-unavailable` with the top-level `code` equal to the infrastructure
  code, never 500; the task stays pending and nothing is committed (F4-01..F4-07, F4-10, F4-11,
  F4-12, F4-13, F4-14). The crash rows (F4-08, F4-09, F4-13b) are in
  `Letflow.Engine.CompleteTaskFormHookCrashTest`. Audit rows are part B. `async: false`
  (application env).

  ## T-4502: what a row here measures, and what it does not depend on

  Two things made this file fail on a loaded machine, and both are settled HERE, in the
  test: the wall clock of the hook and the cost of a tenant are the product's own and
  this change touches neither.

  1. **The wall clock of the hook (50 ms) against the loading of the runtime.** The
     first real run in a fresh VM pays the code loading of the Lua runtime: measured on
     this host on 12 Dec 2026 with the machine at load 12, 325 ms and 725 ms in two
     fresh VMs (the runner's own 5 s wall clock), against the 50 ms the hook allows
     (`min(manifest timeout_ms, 50 ms)`, `Letflow.Scripts.FormValidation.execute/4`).
     That run therefore answers `timeout` -- for the LOADING and not for the script --
     and ExUnit SHUFFLES the tests inside a module (`ExUnit.Runner.shuffle/2`), so a
     DIFFERENT row paid it in every round: the reds of the change lane's checks of
     12 Dec 2026 read `left: "timeout", right: "script_error"` (F4-02), `right:
     "memory_limit_exceeded"` (F4-04) and `right: "budget_exceeded"` (F4-03), 16/20 and
     then 19/20 passed. The runtime is warmed ONCE in `setup_all` (with the runner's own
     5 s wall clock, so the loading is never cut short by the very wall clock it warms
     up against) before any row is measured -- the warm-up the other script suites of
     this repo already use (`Letflow.Engine.CompleteTaskFormHookLocksTest` warms a
     completion the same way, and `Letflow.Scripts.FormValidation`'s own moduledoc says
     a caller should warm the runner once). After it, a measured row answers the refusal
     of its own script: 0.3-0.5 ms measured against the 50 ms of the hook, on the same
     loaded machine.
  2. **ONE tenant for the whole module.** Every case used to provision its own tenant
     (23 of them in this file), and a tenant is a schema clone -- a heavy DDL transaction
     on the shared server, whose `max_connections` (100) is shared by every partition of
     every sibling task. Under load that exhausted the server: the reds of the same
     rounds show `clone_tenant_schema!/1 returned {:error, {:clone_failed,
     %DBConnection.ConnectionError{message: "tcp recv: closed"}}}` and `timed out because
     it queued and checked out the connection for longer than 15000ms` in the F4-14 row,
     the row that provisioned five tenants. The tenant is provisioned once in `setup_all`
     now, and every case writes its own rows (rule, definition, instance, task, user)
     into that one schema, as it did into its own. The file runs in 8 s instead of 78 s.
  3. **The wall clock of the hook (50 ms) against the LOAD of the machine.** The wall
     clock is the product's own and this change does not touch it: `Letflow.Scripts
     .FormValidation.execute/4` lowers every manifest's `timeout_ms` to the 50 ms cap,
     and the runner starts that deadline BEFORE it spawns the worker. The runtime's
     fixed cost -- the fresh Lua state, the parse, the compile -- is charged to it, and
     on a loaded machine that cost is not always inside 50 ms: measured on this host on
     12 Dec 2026 at load 15 to 25, 48 ms, 57 ms and 79 ms (the steady state is 0.3 ms
     to 0.6 ms). When the cost is over the cap, the wall clock answers `timeout`
     BEFORE the script reaches its own limit, and the row reads `timeout` where it
     expects `script_error`, `budget_exceeded`, `memory_limit_exceeded` or
     `output_invalid` -- the reds of 12 Dec 2026 read exactly that
     (`left: "timeout", right: "script_error"` and the two neighbours). The wall clock's
     answer is the ENVIRONMENT's cause and not the script's: these four scripts reach
     their own limit in microseconds, so none of them can time itself out. So the rows
     that are about the script's own refusal ask again while the answer is the wall
     clock's (`complete_503_refusal/3`), and they fail when the script's own refusal
     does not arrive: the criterion is still proved strictly, and the row no longer
     depends on the speed of the machine.
  """

  use Letflow.DataCase, async: false

  import Plug.Conn
  import Plug.Test
  import Ecto.Query

  alias Letflow.Api.Error
  alias Letflow.Api.Response
  alias Letflow.Engine.Lua.ScriptRunner
  alias Letflow.Engine.Task, as: EngineTask
  alias Letflow.Identity
  alias Letflow.Identity.User
  alias Letflow.Scripts.FormValidation
  alias Letflow.Support.ScriptPolicyFixture, as: SP
  alias Letflow.Support.ScriptTaskFixture, as: F
  alias Letflow.Test.SandboxAutoMode

  # T-4502: the ONE warm-up run of the real sandbox (see the moduledoc). The wall clock
  # of the runner here is its own 5 s and NOT the 50 ms of the hook: the run that pays the
  # loading of the runtime must not be cut short by the very wall clock it warms up
  # against. `now` is a fixed timestamp, not the clock.
  setup_all do
    # The restore of the sandbox mode runs LAST: the on_exit callbacks run LIFO, and the
    # teardown of the tenant (registered by the fixture, below) needs the :auto mode to
    # drop its schema. The mode is a pool-wide global, so this module must not leave it
    # in :auto for the files that run after it (ISS-0580).
    on_exit(fn -> SandboxAutoMode.exit_auto_mode!(Letflow.Repo) end)

    :ok = warm_up_runtime()

    # ONE tenant for the whole module (see the moduledoc): a tenant is a schema clone, a
    # heavy DDL transaction, and twenty-three of them in one file are what a loaded
    # machine could not carry.
    tenant = F.tenant!("f4")

    {:ok,
     tenant: %{
       id: tenant.tenant_id,
       schema: tenant.schema_name,
       slug: tenant.tenant.slug
     }}
  end

  # The fixture leaves the sandbox in :auto mode when it provisions a tenant: the writes of
  # a test commit, and the completion under test must leave no transaction open. The
  # tenant is provisioned in setup_all now, so this module's own setup puts the mode back
  # where the fixture used to leave it.
  setup do
    SandboxAutoMode.enter_auto_mode!(Letflow.Repo)
    :ok
  end

  @submitted "SUBMITTED-VALUE-3524"
  @marker "SOURCE-MARKER-3524"
  @codes ~w(script_rejected input_invalid script_error budget_exceeded memory_limit_exceeded
            timeout output_invalid script_busy)

  defmodule FunRunner do
    @moduledoc false
    # `fun.(call_no)` is kept in the application env; the Agent counts the calls.
    def start, do: Agent.start_link(fn -> 0 end, name: __MODULE__)

    def stop do
      Agent.stop(__MODULE__)
    catch
      :exit, _gone -> :ok
    end

    def calls, do: Agent.get(__MODULE__, & &1)

    def run(_source, _input, _opts) do
      n = Agent.get_and_update(__MODULE__, &{&1 + 1, &1 + 1})
      Application.fetch_env!(:letflow, :f4_runner_fun).(n)
    end
  end

  # T-4502: the warm-up of the runtime (see the moduledoc). The admission has eight slots
  # for the whole VM and the wall clock of the runner is the machine's: a busy admission
  # (`:script_busy`) or a machine that cannot serve the call in 5 s (`:timeout`) must not
  # fail the module -- the runtime is loaded either way, and the run is repeated.
  defp warm_up_runtime(attempt \\ 1)

  defp warm_up_runtime(attempt) when attempt <= 5 do
    opts = [
      tenant: "tenant_warmup",
      timeout_ms: 5_000,
      ctx: %{instance_id: "i", node_id: "n", token_id: "t", now: ~U[2026-01-01 00:00:00Z]}
    ]

    case ScriptRunner.run("return { ok = true }", %{}, opts) do
      {:ok, _} ->
        :ok

      {:error, reason, _detail} when reason in [:script_busy, :timeout] ->
        warm_up_runtime(attempt + 1)

      other ->
        raise "the warm-up of the Lua runtime failed: #{inspect(other)}"
    end
  end

  defp warm_up_runtime(attempt),
    do: raise("the Lua runtime did not warm up in #{attempt - 1} attempts")

  defp set_env(key, value) do
    previous = Application.fetch_env(:letflow, key)
    Application.put_env(:letflow, key, value)

    on_exit(fn ->
      case previous do
        {:ok, old} -> Application.put_env(:letflow, key, old)
        :error -> Application.delete_env(:letflow, key)
      end
    end)
  end

  defp stub(fun) do
    case FunRunner.start() do
      {:ok, _pid} -> on_exit(&FunRunner.stop/0)
      {:error, {:already_started, _pid}} -> Agent.update(FunRunner, fn _ -> 0 end)
    end

    set_env(:f4_runner_fun, fun)
    set_env(:form_validation_script_runner, FunRunner)
  end

  # The published script row is immutable and never deleted (LF001 triggers); the pin problems of
  # D5 row 11 are provoked with the triggers off for this statement only (the sandbox transaction
  # is rolled back at the end of the test).
  defp raw_row_change!(schema, sql, params) do
    Repo.query!(~s(ALTER TABLE "#{schema}".script_rules DISABLE TRIGGER USER))
    Repo.query!(sql, params)
    Repo.query!(~s(ALTER TABLE "#{schema}".script_rules ENABLE TRIGGER USER))
  end

  defp break_sha!(ctx, sha) do
    raw_row_change!(
      ctx.schema,
      ~s(UPDATE "#{ctx.schema}".script_rules SET sha256 = $1 WHERE id = $2),
      [sha, Ecto.UUID.dump!(ctx.rule.id)]
    )
  end

  defp drop_row!(ctx) do
    raw_row_change!(
      ctx.schema,
      ~s(DELETE FROM "#{ctx.schema}".script_rules WHERE id = $1),
      [Ecto.UUID.dump!(ctx.rule.id)]
    )
  end

  defp stats, do: %{duration_us: 7, instructions_used: 3, heap_words_at_end: 9}
  defp accept, do: {:ok, %{output: %{"ok" => true}, stats: stats()}}

  defp refuse,
    do:
      {:ok,
       %{
         output: %{
           "ok" => false,
           "code" => "too_small",
           "fields" => [%{"field" => "amount", "code" => "too_small"}]
         },
         stats: stats()
       }}

  defp manifest(limits \\ %{"timeout_ms" => 50}) do
    %{
      "input_schema" => %{
        "type" => "object",
        "properties" => %{"amount" => %{"type" => "integer"}, "note" => %{"type" => "string"}}
      },
      "output_schema" => %{
        "type" => "object",
        "properties" => %{
          "ok" => %{"type" => "boolean"},
          "code" => %{"type" => "string"},
          "fields" => %{"type" => "array"}
        },
        "additionalProperties" => false
      },
      "fail_codes" => [],
      "refusal_codes" => ["too_small"],
      "fields" => ["amount", "note"],
      "limits" => limits
    }
  end

  # A tenant of its own, for the rows that change a tenant-WIDE setting (the kill switch is the
  # singleton row of the schema, so the module's shared tenant must not carry it).
  defp own_tenant!(slug_prefix) do
    tenant = F.tenant!(slug_prefix)
    %{id: tenant.tenant_id, schema: tenant.schema_name, slug: tenant.tenant.slug}
  end

  # T-4502: the tenant is the module's ONE (provisioned in setup_all). The rows of a case
  # (rule, definition, instance, task, user) are its own, so the cases of one test (F4-12,
  # F4-14) never see each other's rows. `:tenant` names a tenant of its own for the rows that
  # change a tenant-WIDE setting (the kill switch is a singleton row of the schema).
  defp setup_case!(test_ctx, opts \\ []) do
    source = Keyword.get(opts, :source, "local m = '#{@marker}'; return { ok = true }")
    limits = Map.merge(%{"timeout_ms" => 50}, Keyword.get(opts, :limits, %{}))

    set_env(:form_validation_hook_enabled, true)

    tenant = Keyword.get(opts, :tenant, test_ctx.tenant)
    schema = tenant.schema
    slug = tenant.slug

    caller =
      %User{}
      |> Ecto.Changeset.change(%{
        username: "f4-#{System.unique_integer([:positive])}",
        display_name: "F4 Caller",
        email: "f4-#{System.unique_integer([:positive])}@example.com",
        password_hash: "__NO_PASSWORD_SET__",
        status: :active,
        auth_source: :internal
      })
      |> Repo.insert!(prefix: schema)

    rule =
      F.published!(
        schema,
        "fv_f4_#{System.unique_integer([:positive])}",
        source,
        manifest(limits),
        hook_kind: "form_validation"
      )

    graph = %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "task",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{
            "role" => caller.id,
            "assignee_type" => "USER",
            "validation_script_key" => rule.key,
            "validation_script_version" => rule.version
          }
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "task"},
        %{"id" => "e2", "source" => "task", "target" => "end"}
      ]
    }

    definition = F.definition!(schema, graph, [])
    instance_id = F.start!(schema, definition, %{}, Ecto.UUID.generate())

    task =
      Repo.one!(from(x in EngineTask, where: x.instance_id == ^instance_id), prefix: schema)

    {:ok, %{plaintext: token}} =
      Identity.create_token(caller.id, %{roles: ["TENANT_ADMIN"], expires_at: nil},
        prefix: schema
      )

    %{
      schema: schema,
      slug: slug,
      caller: caller,
      rule: rule,
      task: task,
      instance_id: instance_id,
      token: token
    }
  end

  defp post_complete(ctx) do
    conn(
      :post,
      "/api/v1/tasks/#{ctx.task.id}/complete",
      Jason.encode!(%{"amount" => 1, "note" => @submitted})
    )
    |> put_req_header("content-type", "application/json")
    |> put_req_header("authorization", "Bearer " <> ctx.token)
    |> put_req_header("x-tenant-slug", ctx.slug)
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  # What a failed completion must leave untouched.
  defp snapshot(ctx) do
    %{
      status: Repo.get!(EngineTask, ctx.task.id, prefix: ctx.schema).status,
      projection: F.projection(ctx.schema, ctx.instance_id),
      events: F.event_types(ctx.schema, ctx.instance_id)
    }
  end

  # The 503 shape WITHOUT the code: the code is the row's own assertion, and the row
  # under the wall clock has to read the code before it knows what to do with it.
  defp assert_503_shape(conn, ctx) do
    assert conn.status == 503
    assert [content_type] = get_resp_header(conn, "content-type")
    assert content_type =~ "application/problem+json"
    body = Jason.decode!(conn.resp_body)
    assert String.ends_with?(body["type"], "service-unavailable")

    for text <- [
          @submitted,
          @marker,
          ctx.rule.key,
          ctx.rule.sha256,
          "Elixir.",
          "Exception",
          "stacktrace",
          "** (",
          "BOOM-SECRET"
        ] do
      refute conn.resp_body =~ text, "body leaked #{inspect(text)}"
    end

    body
  end

  defp assert_503(conn, code, ctx) do
    body = assert_503_shape(conn, ctx)
    assert body["code"] == code
    body
  end

  # T-4502: the wall clock of the hook is the PRODUCT's own: `Letflow.Scripts.FormValidation
  # .execute/4` lowers every manifest's `timeout_ms` to the 50 ms cap, and the runner
  # starts that deadline BEFORE it spawns the worker. On a loaded machine the runtime's
  # fixed cost (the state, the parse, the compile) can exceed the cap -- measured on
  # this host on 12 Dec 2026 at load 15 to 25: 48 ms, 57 ms and 79 ms against the 50 ms
  # -- and the wall clock then answers `timeout` BEFORE the script reaches its own limit.
  # That answer is the ENVIRONMENT's cause, not the script's: each of these scripts
  # reaches its own limit in microseconds, so none of them can time itself out. The row
  # under test is about the script's refusal, so the row asks again while the answer is
  # the wall clock's, and it fails when the script's own refusal does not arrive. A
  # completion that answered 503 committed nothing (asserted below), so asking again is
  # safe. The limit of the asking is bounded, so a hook that always answers `timeout`
  # still fails the row.
  @wallclock_attempts 5

  defp complete_503_refusal(ctx, code, attempt \\ 1) do
    before = snapshot(ctx)
    conn = post_complete(ctx)
    body = assert_503_shape(conn, ctx)
    assert snapshot(ctx) == before
    assert snapshot(ctx).status == :pending
    refute Repo.in_transaction?()

    cond do
      body["code"] == code ->
        body

      body["code"] == "timeout" and attempt < @wallclock_attempts ->
        complete_503_refusal(ctx, code, attempt + 1)

      true ->
        flunk("the hook answered #{inspect(body["code"])} instead of #{inspect(code)}")
    end
  end

  # Runs one completion and checks it left nothing behind. Returns the problem body.
  defp complete_503(ctx, code) do
    before = snapshot(ctx)
    conn = post_complete(ctx)
    body = assert_503(conn, code, ctx)
    assert snapshot(ctx) == before
    assert snapshot(ctx).status == :pending
    refute Repo.in_transaction?()
    body
  end

  defp without_request_members(body), do: Map.drop(body, ["trace_id", "instance"])

  test "F4-01 a refusing verdict stays 422 form_hook_refused (not 503)", test_ctx do
    stub(fn _n -> refuse() end)
    ctx = setup_case!(test_ctx)
    before = snapshot(ctx)
    conn = post_complete(ctx)
    assert conn.status == 422
    assert Jason.decode!(conn.resp_body)["code"] == "form_hook_refused"
    assert snapshot(ctx) == before
    assert snapshot(ctx).status == :pending
  end

  describe "real sandbox rows" do
    setup do
      set_env(:form_validation_script_runner, ScriptRunner)
      :ok
    end

    test "F4-02 script_error", test_ctx do
      ctx = setup_case!(test_ctx, source: "error('#{@marker}')")
      assert %{"code" => "script_error"} = complete_503_refusal(ctx, "script_error")
    end

    test "F4-03 budget_exceeded", test_ctx do
      ctx = setup_case!(test_ctx, source: "while true do end", limits: %{"instructions" => 1000})
      assert %{"code" => "budget_exceeded"} = complete_503_refusal(ctx, "budget_exceeded")
    end

    test "F4-04 memory_limit_exceeded", test_ctx do
      ctx =
        setup_case!(
          test_ctx,
          source: "local t = {} for i = 1, 100000000 do t[i] = {i} end return { ok = true }",
          limits: %{"heap_words" => 20_000, "instructions" => 10_000_000}
        )

      assert %{"code" => "memory_limit_exceeded"} =
               complete_503_refusal(ctx, "memory_limit_exceeded")
    end

    test "F4-05 timeout", test_ctx do
      ctx =
        setup_case!(
          test_ctx,
          source: "while true do local s = string.rep('x', 1000000) end",
          limits: %{
            "instructions" => 10_000_000,
            "timeout_ms" => FormValidation.max_timeout_ms()
          }
        )

      assert %{"code" => "timeout"} = complete_503(ctx, "timeout")
    end

    test "F4-06 output_invalid", test_ctx do
      ctx =
        setup_case!(test_ctx,
          source: "return { ok = false, code = 'not_in_manifest', fields = {} }"
        )

      assert %{"code" => "output_invalid"} = complete_503_refusal(ctx, "output_invalid")
    end
  end

  describe "F4-07 script_busy" do
    test "busy on every attempt: exactly 3 calls, then 503 script_busy", test_ctx do
      stub(fn _n -> {:error, :script_busy, %{}} end)
      ctx = setup_case!(test_ctx)
      assert %{"code" => "script_busy"} = complete_503(ctx, "script_busy")
      assert FunRunner.calls() == 3
    end

    test "busy once, then accepted: 200 after 2 calls", test_ctx do
      stub(fn
        1 -> {:error, :script_busy, %{}}
        _ -> accept()
      end)

      ctx = setup_case!(test_ctx)
      conn = post_complete(ctx)
      assert conn.status == 200
      assert FunRunner.calls() == 2
      assert Repo.get!(EngineTask, ctx.task.id, prefix: ctx.schema).status == :completed
    end
  end

  describe "F4-10 kill switch (criterion 7)" do
    test "flag false at run time: 503 script_rejected, the runner is never called", test_ctx do
      stub(fn _n -> accept() end)
      ctx = setup_case!(test_ctx)
      Application.put_env(:letflow, :form_validation_hook_enabled, false)
      assert %{"code" => "script_rejected"} = complete_503(ctx, "script_rejected")
      assert FunRunner.calls() == 0
    end

    test "same completion with the flag true is accepted", test_ctx do
      stub(fn _n -> accept() end)
      ctx = setup_case!(test_ctx)
      assert post_complete(ctx).status == 200
      assert FunRunner.calls() == 1
    end

    test "the flag defaults to false when the key is absent" do
      Application.delete_env(:letflow, :form_validation_hook_enabled)
      on_exit(fn -> Application.delete_env(:letflow, :form_validation_hook_enabled) end)
      refute Letflow.Scripts.form_validation_enabled?()
    end
  end

  # L08-S5: the tenant's OWN kill switch (the latch of the tenant's script policy row) reaches
  # the form check. It is a different switch from the application flag of F4-10: the flag says
  # "this installation does not run form checks", the latch says "this tenant's scripts are
  # killed". The tenant of these rows is its own (the latch is a singleton row of the schema),
  # so the module's shared tenant keeps its switch off for the other rows.
  describe "L08-S5: the tenant's own kill switch reaches the form check" do
    test "the switch on: 409 scripts_disabled, the runner is never called, nothing is committed",
         test_ctx do
      stub(fn _n -> accept() end)
      ctx = setup_case!(test_ctx, tenant: own_tenant!("f4-kill"))
      SP.kill_switch!(ctx.schema, true)

      before = snapshot(ctx)
      conn = post_complete(ctx)

      assert conn.status == 409
      body = Jason.decode!(conn.resp_body)
      assert body["code"] == "scripts_disabled"
      assert String.ends_with?(body["type"], "scripts-disabled")
      assert FunRunner.calls() == 0
      assert snapshot(ctx) == before
      assert snapshot(ctx).status == :pending
      refute Repo.in_transaction?()

      # The refusal is audited like every other hook run (REQ-632 criterion 5): one row, in
      # the tenant's own schema, with the code as its outcome.
      assert [row] =
               Repo.all(
                 from(a in Letflow.Audit.Entry, where: a.action == "task.form_hook_run"),
                 prefix: ctx.schema
               )

      assert row.after_state["outcome"] == "scripts_disabled"
      assert row.after_state["instructions_used"] == 0
      assert row.after_state["heap_words_at_end"] == 0
    end

    test "the switch off: the same completion is accepted and the script ran", test_ctx do
      stub(fn _n -> accept() end)
      ctx = setup_case!(test_ctx, tenant: own_tenant!("f4-kill-off"))

      assert post_complete(ctx).status == 200
      assert FunRunner.calls() == 1
      assert Repo.get!(EngineTask, ctx.task.id, prefix: ctx.schema).status == :completed
    end
  end

  describe "F4-11 pin problems answer script_rejected" do
    setup do
      stub(fn _n -> accept() end)
      :ok
    end

    test "revoked version", test_ctx do
      ctx = setup_case!(test_ctx)
      F.revoke_raw!(ctx.schema, ctx.rule)
      assert %{"code" => "script_rejected"} = complete_503(ctx, "script_rejected")
      assert FunRunner.calls() == 0
    end

    test "sha256 mismatch", test_ctx do
      ctx = setup_case!(test_ctx)

      break_sha!(ctx, String.duplicate("a", 64))

      assert %{"code" => "script_rejected"} = complete_503(ctx, "script_rejected")
      assert FunRunner.calls() == 0
    end

    test "pin row missing", test_ctx do
      ctx = setup_case!(test_ctx)

      drop_row!(ctx)

      assert %{"code" => "script_rejected"} = complete_503(ctx, "script_rejected")
      assert FunRunner.calls() == 0
    end
  end

  describe "F4-12 all eight infrastructure codes" do
    test "seven reach the router through the real route: 503, code equal, never 500", test_ctx do
      for code <- @codes -- ["script_rejected", "input_invalid"] do
        stub(fn _n -> {:error, String.to_existing_atom(code), %{}} end)
        ctx = setup_case!(test_ctx)
        assert %{"code" => ^code} = complete_503(ctx, code)
      end

      # script_rejected: the kill switch
      stub(fn _n -> accept() end)
      ctx = setup_case!(test_ctx)
      Application.put_env(:letflow, :form_validation_hook_enabled, false)
      assert %{"code" => "script_rejected"} = complete_503(ctx, "script_rejected")
    end

    test "input_invalid is covered at the constructor: check_facts never fails on a real completion" do
      problem = Error.form_hook_failed(:input_invalid)
      assert problem.status == 503
      assert problem.extensions == %{"code" => "input_invalid"}

      conn = Response.form_hook_failed(conn(:post, "/x"), :input_invalid)
      assert conn.status == 503
      body = Jason.decode!(conn.resp_body)
      assert body["code"] == "input_invalid"
      assert String.ends_with?(body["type"], "service-unavailable")
    end

    test "the constructor takes only the eight atoms" do
      for code <- @codes,
          do: assert(Error.form_hook_failed(String.to_existing_atom(code)).status == 503)

      # The two calls below are the POINT of the row: the constructor refuses anything
      # that is not one of the eight atoms. The type checker of the product narrows the
      # argument to those eight (the guard `when code in @form_hook_failed_codes`), so
      # the two calls go through `apply/3`: the same function, the same values, without
      # a compile-time warning in a file CI compiles with warnings-as-errors.
      assert_raise FunctionClauseError, fn ->
        apply(Error, :form_hook_failed, [:anything_else])
      end

      assert_raise FunctionClauseError, fn ->
        apply(Error, :form_hook_failed, ["script_error"])
      end
    end

    test "two different scripts failing with one code give identical bodies", test_ctx do
      stub(fn _n -> {:error, :script_error, %{}} end)
      a = setup_case!(test_ctx, source: "return { ok = true } -- first")
      b = setup_case!(test_ctx, source: "return { ok = true } -- second")
      body_a = complete_503(a, "script_error")
      body_b = complete_503(b, "script_error")
      assert without_request_members(body_a) == without_request_members(body_b)
    end
  end

  describe "criterion 9 unexpected exception in the hook" do
    test "F4-13 a raising runner answers 503 script_error with no stack trace and no oracle",
         test_ctx do
      stub(fn _n -> raise "BOOM-SECRET" end)
      ctx = setup_case!(test_ctx)
      assert %{"code" => "script_error"} = complete_503(ctx, "script_error")
    end

    test "F4-14 the five script_rejected causes answer identical bodies", test_ctx do
      stub(fn _n -> accept() end)

      # 1 kill switch
      one = setup_case!(test_ctx)
      Application.put_env(:letflow, :form_validation_hook_enabled, false)
      b1 = complete_503(one, "script_rejected")
      Application.put_env(:letflow, :form_validation_hook_enabled, true)

      # 2 revoked
      two = setup_case!(test_ctx)
      F.revoke_raw!(two.schema, two.rule)
      b2 = complete_503(two, "script_rejected")

      # 3 sha mismatch
      three = setup_case!(test_ctx)

      break_sha!(three, String.duplicate("b", 64))

      b3 = complete_503(three, "script_rejected")

      # 4 pin row missing
      four = setup_case!(test_ctx)

      drop_row!(four)

      b4 = complete_503(four, "script_rejected")

      # 5 a version number that exists only in another tenant: a rule published in the
      # schema of ANOTHER tenant under the same key does not exist in the schema of the
      # tenant under test (T-4502: the case lives in the module's own tenant, so the
      # other tenant is the one this row provisions -- ONE tenant, not five).
      five = setup_case!(test_ctx)

      drop_row!(five)

      other = F.tenant!("f4-other")

      F.published!(other.schema_name, five.rule.key, "return { ok = true }", manifest(),
        hook_kind: "form_validation"
      )

      b5 = complete_503(five, "script_rejected")

      bodies = Enum.map([b1, b2, b3, b4, b5], &without_request_members/1)
      assert bodies |> Enum.uniq() |> length() == 1
    end
  end
end

defmodule Letflow.Engine.ModuleCallRuntimeTest do
  @moduledoc """
  T-3192 (D-204 task P2b, `docs/design-module-process-conversion.md` section 3.2): the RUN TIME
  of a `module_call` step. The step runs in the transaction that ENTERS its node (a start or a
  task completion), through the real activation path and the real `Letflow.Engine`.

  The FAKED module entry of P1 is `fixture_ledger_post.post_alpha` of the test-only module
  `Letflow.Modules.FixtureLedgerPost` (permission `:FxlpPost`; classes `:write_module_record`,
  `:ledger_post`). Its handler writes one `fxlp_note` record and, given `posting`, one ledger
  entry.

  `async: false`: module installs and DDL.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.EventStore.Event
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Instances.StepLog
  alias Letflow.LedgerPostFixture, as: PFx
  alias Letflow.Repo

  @function "fixture_ledger_post.post_alpha"
  # T-3048: a posting call needs an approval before it, so a step the START enters uses the
  # entry that posts no ledger.
  @plain "fixture_ledger_post.plain"

  # ── graphs ───────────────────────────────────────────────────────────────────────────────

  defp call_node(id, note_var, extra_args \\ %{}) do
    %{
      "id" => id,
      "node_type" => "SERVICE_TASK",
      "attributes" => %{
        "module_call" => %{
          "function" => @function,
          "args" => Map.merge(%{"note" => %{"var" => note_var}}, extra_args)
        }
      }
    }
  end

  defp human(id, extra \\ %{}),
    do: %{
      "id" => id,
      "node_type" => "HUMAN_TASK",
      "attributes" =>
        Map.merge(%{"role" => "REVIEWER", "required_permission" => "FxlpPost"}, extra)
    }

  defp plain_node(id, note_var),
    do: put_in(call_node(id, note_var), ["attributes", "module_call", "function"], @plain)

  # START -> the given nodes in order -> END.
  defp chain(middle) do
    nodes =
      [%{"id" => "start", "node_type" => "START"}] ++
        middle ++ [%{"id" => "end", "node_type" => "END"}]

    edges =
      nodes
      |> Enum.map(& &1["id"])
      |> Enum.chunk_every(2, 1, :discard)
      |> Enum.with_index(1)
      |> Enum.map(fn {[a, b], i} -> %{"id" => "e#{i}", "source" => a, "target" => b} end)

    %{"nodes" => nodes, "edges" => edges}
  end

  # ── helpers ──────────────────────────────────────────────────────────────────────────────

  defp tenant!(slug), do: PFx.case!(slug, [])

  defp activator(ctx, credential) do
    Activator.from_auth_context(
      %{user_id: ctx.completer.id, roles: ["TENANT_ADMIN"], credential: credential},
      false
    )
  end

  defp activate(ctx, graph, credential \\ :oidc) do
    {:ok, draft} =
      Definitions.create(
        %{name: Fx.unique("t3192"), version: "1.0", graph: graph, created_by: ctx.completer.id},
        prefix: ctx.schema
      )

    Definitions.activate(draft.id, prefix: ctx.schema, activator: activator(ctx, credential))
  end

  defp activate!(ctx, graph, credential \\ :oidc) do
    {:ok, %{definition: definition}} = activate(ctx, graph, credential)
    definition
  end

  defp start(ctx, definition, variables, opts \\ [module_start: true]) do
    Engine.create(
      %{
        definition_id: definition.id,
        initial_variables: variables,
        actor_id: ctx.completer.id,
        idempotency_key: Fx.unique("t3192-start")
      },
      Keyword.merge([prefix: ctx.schema], opts)
    )
  end

  defp complete(ctx, instance_id) do
    task = Fx.pending_task!(ctx.schema, instance_id)
    PFx.complete(%{ctx | task: task})
  end

  defp person!(ctx, roles),
    do: Letflow.Support.TokenMintFixture.role_holder!(ctx.schema, roles)

  defp complete_as(ctx, instance_id, user, output \\ %{}) do
    task = Fx.pending_task!(ctx.schema, instance_id)

    Engine.complete_task(
      task.id,
      %{
        output_variables: output,
        actor_id: user.id,
        idempotency_key: Fx.unique("t3457-complete")
      },
      prefix: ctx.schema,
      credential: :oidc
    )
  end

  # The distinct actors of the entity events of the `fxlp_note` writes (of one instance's
  # records when its id is given).
  defp record_event_actors(ctx, instance_id \\ nil) do
    filter =
      if instance_id,
        do: "AND e.metadata->>'source.instance_id' = '#{instance_id}'",
        else: ""

    %{rows: rows} =
      Repo.query!(
        ~s(SELECT DISTINCT e.actor_id::text FROM "#{ctx.schema}"."events" e ) <>
          ~s(WHERE e.payload->>'entity_type' = 'fxlp_note' #{filter})
      )

    List.flatten(rows)
  end

  defp projection(ctx, instance_id),
    do: Repo.get_by!(InstanceProjection, [instance_id: instance_id], prefix: ctx.schema)

  defp notes(ctx) do
    %{rows: rows} =
      Repo.query!(
        ~s(SELECT field_values->>'note' FROM "#{ctx.schema}"."entity_record_latest" WHERE entity_type = 'fxlp_note' ORDER BY 1)
      )

    List.flatten(rows)
  end

  defp events(ctx, instance_id) do
    Event
    |> where([e], e.instance_id == ^instance_id)
    |> order_by([e], asc: e.sequence_number)
    |> Repo.all(prefix: ctx.schema)
  end

  defp event_types(ctx, instance_id),
    do: ctx |> events(instance_id) |> Enum.map(& &1.event_type)

  defp step_log(ctx, instance_id) do
    {:ok, steps} = StepLog.steps(instance_id, prefix: ctx.schema)
    Map.new(steps, &{&1.node_id, &1})
  end

  # The instances of `definition` (the type instances `EntityPort.prepare/2` creates before a
  # command belong to no definition and are not counted).
  defp instance_count(ctx, definition) do
    InstanceProjection
    |> where([p], p.definition_id == ^definition.id)
    |> Repo.aggregate(:count, prefix: ctx.schema)
  end

  defp refusal_details(ctx),
    do:
      ctx.schema |> Fx.audit_rows("entity_write.refused") |> Enum.map(& &1.after_state["detail"])

  # ── the runs ─────────────────────────────────────────────────────────────────────────────

  describe "RT-1 the step runs in the entering transaction" do
    for prebuilt? <- [false, true] do
      @prebuilt prebuilt?
      test "B1 handler context names the completing person, prebuilt=#{prebuilt?}" do
        ctx = tenant!("t3457-actor")
        other = person!(ctx, ["TENANT_ADMIN"])

        node = plain_node("record", "n")

        node =
          if @prebuilt do
            put_in(node, ["attributes", "module_call", "writes"], %{"note_id" => "string"})
          else
            node
          end

        definition = activate!(ctx, chain([human("work"), node, plain_node("next", "n")]))
        assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "context:actor"})
        assert {:ok, %{instance_status: :completed}} = complete(%{ctx | completer: other}, id)

        assert length(notes(ctx)) == 2

        for note <- notes(ctx) do
          assert Jason.decode!(note) == %{
                   "actor_id" => other.id,
                   "subject_id" => ctx.completer.id,
                   "activator_id" => ctx.completer.id
                 }
        end

        # The entity events of the writes name the same person.
        assert record_event_actors(ctx) == [other.id]
      end
    end

    test "B2 a step with no human task before it keeps the platform sentinel" do
      ctx = tenant!("t3457-start")
      definition = activate!(ctx, chain([plain_node("record", "n"), human("later")]))
      assert {:ok, _} = start(ctx, definition, %{"n" => "context:actor"})

      sentinel = Letflow.EventStore.platform_actor_id()
      assert [note] = notes(ctx)

      assert Jason.decode!(note) == %{
               "actor_id" => sentinel,
               "subject_id" => ctx.completer.id,
               "activator_id" => ctx.completer.id
             }

      assert record_event_actors(ctx) == [sentinel]
    end

    test "B3 each instance names its own completer, whatever the output variables say" do
      ctx = tenant!("t3457-own")
      alice = person!(ctx, ["TENANT_ADMIN"])
      bob = person!(ctx, ["TENANT_ADMIN"])
      definition = activate!(ctx, chain([human("work"), plain_node("record", "n")]))

      assert {:ok, %{instance_id: first}} =
               start(ctx, definition, %{"n" => "context:actor"})

      assert {:ok, %{instance_id: second}} =
               start(ctx, definition, %{"n" => "context:actor"})

      for {id, person, forged} <- [{first, alice, bob}, {second, bob, alice}] do
        output = %{"actor_id" => forged.id, "completed_by" => forged.id}
        assert {:ok, %{instance_status: :completed}} = complete_as(ctx, id, person, output)
      end

      assert notes(ctx) |> Enum.map(&Jason.decode!(&1)["actor_id"]) |> Enum.sort() ==
               Enum.sort([alice.id, bob.id])

      for {id, person} <- [{first, alice}, {second, bob}] do
        assert record_event_actors(ctx, id) == [person.id]
      end
    end

    test "B4 the actor is no authority: the step runs on the activator's permission alone" do
      ctx = tenant!("t3457-noperm")
      outsider = person!(ctx, ["REVIEWER"])
      refute Letflow.Engine.ModuleStep.holds_permission?(outsider.id, :FxlpPost, ctx.schema)

      work = update_in(human("work"), ["attributes"], &Map.delete(&1, "required_permission"))
      definition = activate!(ctx, chain([work, plain_node("record", "n")]))

      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "context:actor"})
      assert {:ok, %{instance_status: :completed}} = complete_as(ctx, id, outsider)

      assert [note] = notes(ctx)
      assert Jason.decode!(note)["actor_id"] == outsider.id
      assert Jason.decode!(note)["subject_id"] == ctx.completer.id
      refute Letflow.Engine.ModuleStep.holds_permission?(outsider.id, :FxlpPost, ctx.schema)
    end

    test "B5 a completer who holds the permission does not lend it to an activator who lost it" do
      ctx = tenant!("t3457-lost")
      holder = person!(ctx, ["TENANT_ADMIN"])
      assert Letflow.Engine.ModuleStep.holds_permission?(holder.id, :FxlpPost, ctx.schema)

      definition = activate!(ctx, chain([human("work"), plain_node("record", "n")]))
      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "context:actor"})
      PFx.revoke_roles!(ctx)

      assert {:error, :entity_write_needs_reactivation} = complete_as(ctx, id, holder)
      assert notes(ctx) == []
      assert refusal_details(ctx) == ["activator_lost_permission"]
    end

    test "a start runs the step it enters and stops at the next human task" do
      ctx = tenant!("t3192-start")
      definition = activate!(ctx, chain([plain_node("first", "a"), human("approve")]))

      assert {:ok, created} = start(ctx, definition, %{"a" => "from-start"})

      assert created.status == :active
      assert created.current_nodes == ["approve"]
      assert notes(ctx) == ["from-start"]
      assert projection(ctx, created.instance_id).current_nodes == ["approve"]
      assert Fx.pending_task!(ctx.schema, created.instance_id).node_id == "approve"

      types = event_types(ctx, created.instance_id)
      assert "TASK_ENTITY_WRITES_APPLIED" in types
      assert "SERVICE_TASK_COMPLETED" in types
    end

    test "a completion runs the chain of steps it enters, in the definition's order" do
      ctx = tenant!("t3192-complete")

      definition =
        activate!(
          ctx,
          chain([human("approve"), call_node("second", "b"), call_node("third", "c")])
        )

      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"b" => "bee", "c" => "cee"})
      assert notes(ctx) == []

      assert {:ok, result} = complete(ctx, id)

      assert result.instance_status == :completed
      assert result.current_nodes == []
      assert projection(ctx, id).status == :completed
      assert notes(ctx) == ["bee", "cee"]

      # Replay of the log gives the live state and runs no handler again.
      assert {:ok, %{instance_state: state}} =
               Letflow.Engine.Reconstruction.reconstruct_instance(id, prefix: ctx.schema)

      assert state.status == :completed
      assert state.variables == projection(ctx, id).variables
      assert notes(ctx) == ["bee", "cee"]

      assert ctx.schema
             |> Fx.audit_rows("entity_write.process_step")
             |> Enum.map(&{&1.actor_id, &1.after_state["activator_id"]})
             |> Enum.uniq() == [{ctx.completer.id, ctx.completer.id}]

      assert ctx
             |> events(id)
             |> Enum.filter(&(&1.event_type == "SERVICE_TASK_COMPLETED"))
             |> Enum.map(& &1.payload["node_id"]) == ["second", "third"]
    end

    test "the step log row says who, when, the result, the duration and the function only" do
      ctx = tenant!("t3192-log")
      definition = activate!(ctx, chain([human("approve"), call_node("post", "secret_note")]))
      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"secret_note" => "s3cr3t"})
      assert {:ok, _} = complete(ctx, id)

      row = step_log(ctx, id)["post"]

      assert row.node_type == "SERVICE_TASK"
      assert row.step == @function
      assert row.actor_id == ctx.completer.id
      assert row.result == "completed"
      assert %DateTime{} = row.started_at
      assert %DateTime{} = row.ended_at
      assert is_integer(row.duration_ms) and row.duration_ms >= 0
      assert row.attempts == 1
      assert row.last_failure_kind == nil
      refute inspect(row) =~ "s3cr3t"

      completed =
        Enum.find(events(ctx, id), &(&1.event_type == "SERVICE_TASK_COMPLETED"))

      assert completed.payload["decoded_body"] == %{}
      refute Jason.encode!(completed.payload) =~ "s3cr3t"
    end

    test "a posting step writes the ledger entry under the signed consent of the activator" do
      ctx = tenant!("t3192-ledger")

      posting = %{"posting" => %{"const" => PFx.posting("receipt", "a", "5")}}
      definition = activate!(ctx, chain([human("approve"), call_node("post", "n", posting)]))

      assert definition.activated_by["ledger_consent_nodes"] == ["post"]
      assert definition.activated_by["credential"] == "oidc"
      assert definition.activated_by["module_functions"] == [@function]

      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "posted"})
      assert {0, 0, 0, 0} = PFx.ledger_counts(ctx.schema)

      assert {:ok, %{instance_status: :completed}} = complete(ctx, id)
      assert {1, 1, 1, 1} = PFx.ledger_counts(ctx.schema)
      assert [posted] = Fx.audit_rows(ctx.schema, "ledger.posted")
      assert posted.actor_id == ctx.completer.id
    end
  end

  # Decision 0094, amendment 2026-11-30 (T-3449): the whole run of a parent whose child merges
  # nothing -- activation, the dispatch guard on the pinned graph, the child, and the merge.
  describe "RT-1b a write-like step beside a SUB_PROCESS whose interface declares no outputs" do
    test "the step runs, the child completes and merges nothing into the parent" do
      ctx = tenant!("t3449-run")
      child_name = Fx.unique("t3449-child")

      {:ok, child_draft} =
        Definitions.create(
          %{
            name: child_name,
            version: "1.0",
            graph: chain([human("inner")]),
            created_by: ctx.completer.id
          },
          prefix: ctx.schema
        )

      {:ok, _} = Definitions.activate(child_draft.id, prefix: ctx.schema)

      child = %{
        "id" => "sub",
        "node_type" => "SUB_PROCESS",
        "attributes" => %{
          "definition_name" => child_name,
          "interface" => %{"inputs" => [], "outputs" => []}
        }
      }

      definition = activate!(ctx, chain([human("approve"), call_node("post", "a"), child]))

      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"a" => "parent-value"})
      assert {:ok, %{instance_status: :active}} = complete(ctx, id)
      assert notes(ctx) == ["parent-value"]

      child_instance =
        InstanceProjection
        |> where([p], p.parent_instance_id == ^id)
        |> Repo.one!(prefix: ctx.schema)

      task = Fx.pending_task!(ctx.schema, child_instance.instance_id)

      assert {:ok, %{instance_status: :completed}} =
               Engine.complete_task(
                 task.id,
                 %{
                   output_variables: %{"a" => "child-value"},
                   actor_id: ctx.completer.id,
                   idempotency_key: Fx.unique("t3449-inner")
                 },
                 prefix: ctx.schema,
                 credential: :oidc
               )

      assert projection(ctx, id).status == :completed
      assert projection(ctx, id).variables == %{"a" => "parent-value"}
    end
  end

  describe "RT-2 failure and retry: all or nothing" do
    test "a refused step rolls the whole completion back and the task stays pending" do
      ctx = tenant!("t3192-refuse")

      # `b` is absent from the variables: the handler's required `note` cannot be resolved.
      definition =
        activate!(ctx, chain([human("approve"), call_node("ok", "a"), call_node("bad", "b")]))

      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"a" => "never"})
      before = event_types(ctx, id)

      assert {:error, {:entity_write_refused, 0, :validation_failed}} = complete(ctx, id)

      assert notes(ctx) == []
      assert event_types(ctx, id) == before
      assert projection(ctx, id).current_nodes == ["approve"]
      assert Fx.pending_task!(ctx.schema, id).node_id == "approve"
      assert refusal_details(ctx) == ["handler_invalid_arguments"]
    end

    test "a refused start writes nothing at all" do
      ctx = tenant!("t3192-refuse-start")
      definition = activate!(ctx, chain([plain_node("first", "missing"), human("approve")]))
      events_before = Repo.aggregate(Event, :count, prefix: ctx.schema)

      assert {:error, {:entity_write_refused, 0, :validation_failed}} =
               start(ctx, definition, %{})

      assert instance_count(ctx, definition) == 0
      assert Repo.aggregate(Event, :count, prefix: ctx.schema) == events_before
      assert notes(ctx) == []
    end

    test "a refusal of the activator's authority is retried once the authority is back" do
      ctx = tenant!("t3192-retry")
      definition = activate!(ctx, chain([human("approve"), call_node("post", "n")]))
      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "retried"})

      # A second, still authorised person completes; the activator is deactivated meanwhile.
      activator = Repo.get!(Letflow.Identity.User, ctx.completer.id, prefix: ctx.schema)

      activator
      |> Ecto.Changeset.change(%{status: :inactive})
      |> Repo.update!(prefix: ctx.schema)

      task = Fx.pending_task!(ctx.schema, id)

      other = %{
        output_variables: %{},
        actor_id: ctx.user.id,
        idempotency_key: Fx.unique("t3192-complete")
      }

      assert {:error, :entity_write_needs_reactivation} =
               Engine.complete_task(task.id, other, prefix: ctx.schema, credential: :oidc)

      assert notes(ctx) == []
      assert Fx.pending_task!(ctx.schema, id).id == task.id

      Repo.get!(Letflow.Identity.User, ctx.completer.id, prefix: ctx.schema)
      |> Ecto.Changeset.change(%{status: :active})
      |> Repo.update!(prefix: ctx.schema)

      assert {:ok, %{instance_status: :completed}} =
               Engine.complete_task(task.id, other, prefix: ctx.schema, credential: :oidc)

      assert notes(ctx) == ["retried"]
    end

    test "an activator who lost the permission is refused" do
      ctx = tenant!("t3192-lost")
      definition = activate!(ctx, chain([human("approve"), call_node("post", "n")]))
      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "x"})
      PFx.revoke_roles!(ctx)

      assert {:error, :entity_write_needs_reactivation} = complete(ctx, id)
      assert notes(ctx) == []
      assert refusal_details(ctx) == ["activator_lost_permission"]
    end

    test "a tampered activation document is refused, whatever it claims" do
      ctx = tenant!("t3192-tamper")
      definition = activate!(ctx, chain([human("approve"), call_node("post", "n")]))
      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "x"})

      tampered = Map.put(definition.activated_by, "ledger_consent_nodes", ["post", "other"])
      Repo.query!(~s(ALTER TABLE "#{ctx.schema}"."process_definitions" DISABLE TRIGGER USER))

      {1, _} =
        Repo.update_all(
          from(d in ProcessDefinition, where: d.id == ^definition.id),
          [set: [activated_by: tampered]],
          prefix: ctx.schema
        )

      Repo.query!(~s(ALTER TABLE "#{ctx.schema}"."process_definitions" ENABLE TRIGGER USER))

      assert {:error, :entity_write_needs_reactivation} = complete(ctx, id)
      assert refusal_details(ctx) == ["signature_invalid"]
    end

    test "an uninstalled module is refused" do
      ctx = tenant!("t3192-uninstalled")
      definition = activate!(ctx, chain([human("approve"), call_node("post", "n")]))
      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "x"})

      Repo.query!(
        ~s(UPDATE "#{ctx.schema}"."tenant_modules" SET status = 'uninstalled' WHERE module_id = 'fixture_ledger_post')
      )

      assert {:error, {:entity_write_refused, 0, :write_not_permitted}} = complete(ctx, id)
      assert notes(ctx) == []
      assert refusal_details(ctx) == ["module_not_installed"]
    end

    test "a posting activated with an API token is refused and nothing is posted" do
      ctx = tenant!("t3192-token")
      posting = %{"posting" => %{"const" => PFx.posting("receipt", "a", "5")}}

      definition =
        activate!(ctx, chain([human("approve"), call_node("post", "n", posting)]), :api_token)

      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "x"})

      assert {:error, {:entity_write_refused, _index, :write_not_permitted}} = complete(ctx, id)
      assert {0, 0, 0, 0} = PFx.ledger_counts(ctx.schema)
      assert notes(ctx) == []
    end

    test "a loop of steps with no task in it is cut off and nothing is written" do
      ctx = tenant!("t3192-loop")

      graph = %{
        "nodes" => [
          %{"id" => "start", "node_type" => "START"},
          plain_node("again", "n"),
          %{"id" => "gate", "node_type" => "EXCLUSIVE_GATEWAY"},
          %{"id" => "end", "node_type" => "END"}
        ],
        "edges" => [
          %{"id" => "e1", "source" => "start", "target" => "again"},
          %{"id" => "e2", "source" => "again", "target" => "gate"},
          %{
            "id" => "e3",
            "source" => "gate",
            "target" => "again",
            "condition" => "variables.go == true"
          },
          %{"id" => "e4", "source" => "gate", "target" => "end", "is_default" => true}
        ]
      }

      definition = activate!(ctx, graph)

      assert {:error, {:entity_write_refused, 0, :validation_failed}} =
               start(ctx, definition, %{"n" => "loop", "go" => true})

      assert notes(ctx) == []

      # The same definition with the loop condition off runs the step once.
      assert {:ok, %{status: :completed}} =
               start(ctx, definition, %{"n" => "once", "go" => false})

      assert notes(ctx) == ["once"]
    end
  end

  describe "RT-3 who may start and what may be switched on" do
    test "only the module's start code starts it; every other caller sees an unknown definition" do
      ctx = tenant!("t3192-modonly")
      definition = activate!(ctx, chain([plain_node("first", "a"), human("approve")]))

      caller = %{
        user_id: ctx.completer.id,
        tenant_id: ctx.tenant.tenant_id,
        roles: ["TENANT_ADMIN"]
      }

      for opts <- [[], [auth_context: caller], [module_start: false, auth_context: caller]] do
        assert {:error, :definition_not_found} = start(ctx, definition, %{"a" => "forged"}, opts)
      end

      assert instance_count(ctx, definition) == 0
      assert notes(ctx) == []
    end

    test "a completer may not write a variable the step reads" do
      ctx = tenant!("t3192-forge")
      definition = activate!(ctx, chain([human("approve"), call_node("post", "n")]))
      assert {:ok, %{instance_id: id}} = start(ctx, definition, %{"n" => "from-start"})
      task = Fx.pending_task!(ctx.schema, id)

      assert {:error, {:output_refused, %{rejected_keys: ["n"]}}} =
               Engine.complete_task(
                 task.id,
                 %{
                   output_variables: %{"n" => "forged"},
                   actor_id: ctx.completer.id,
                   idempotency_key: Fx.unique("t3192-forge")
                 },
                 prefix: ctx.schema,
                 credential: :oidc
               )

      assert notes(ctx) == []
    end

    test "a step no start or completion can enter is refused at activation" do
      ctx = tenant!("t3192-entry")

      timer = %{
        "id" => "wait",
        "node_type" => "TIMER",
        "attributes" => %{"duration_iso8601" => "PT1H"}
      }

      escalating =
        human("approve", %{
          "escalation_timer_duration" => "PT1H",
          "escalation_role" => "REVIEWER"
        })

      for middle <- [
            [human("first"), timer, call_node("post", "n")],
            [escalating, call_node("post", "n")]
          ] do
        assert {:error, {:platform_calls_invalid, violations}} = activate(ctx, chain(middle))

        assert Enum.map(violations, &{&1.node_id, &1.code}) == [
                 {"post", :module_call_entry_not_supported}
               ]
      end
    end

    test "a writes declaration that is no mapping of outputs is refused" do
      ctx = tenant!("t3192-writes")
      node = plain_node("post", "n")

      node =
        put_in(node, ["attributes", "module_call", "writes"], [%{"name" => "note_id"}])

      assert {:error, {:platform_calls_invalid, [%{code: :module_call_writes_unsupported}]}} =
               activate(ctx, chain([node]))
    end
  end
end

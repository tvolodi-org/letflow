defmodule Letflow.Engine.ModuleCallApprovalTest do
  @moduledoc """
  T-3048 (D-204 task P4, `docs/design/module-process-conversion.md` section 2.3): four eyes as a
  gateway on a process parameter, the approval-path fence of activation and its run-time twin.

  The graph under test is the design's own shape, with the fixture module's posting entry in the
  place of the module's posting:

      start -> submit -> eyes (approval.four_eyes_required, node_id "approve") -> eyes_gate
      eyes_gate --[variables.four_eyes == true]--> approve (distinct_from submit) -> post
      eyes_gate --(default)--> self (approval.record_self_approval) -> post -> end

  Every other graph here is a tenant COPY of it with something dropped or bent.

  `async: false`: module installs and DDL.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.ModuleCalls
  alias Letflow.Definitions.PlatformCalls
  alias Letflow.Engine
  alias Letflow.Engine.ApprovalRuleSetting
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.LedgerPostFixture, as: PFx
  alias Letflow.Repo
  alias Letflow.Support.PlatformTenantFixture
  alias Letflow.Support.TokenMintFixture

  @post "fixture_ledger_post.post_alpha"
  @required "approval.four_eyes_required"
  @record "approval.record_self_approval"

  # ── graphs ───────────────────────────────────────────────────────────────────────────────

  defp node(id, type, attributes \\ %{}),
    do: %{"id" => id, "node_type" => type, "attributes" => attributes}

  defp submit(extra \\ %{}),
    do: node("submit", "HUMAN_TASK", Map.merge(%{"role" => "SUBMITTER"}, extra))

  defp approve(extra \\ %{}) do
    node(
      "approve",
      "HUMAN_TASK",
      Map.merge(
        %{
          "role" => "APPROVER",
          "required_permission" => "FxlpPost",
          "distinct_from" => ["submit"]
        },
        extra
      )
    )
  end

  defp eyes(target \\ %{"const" => "approve"}, writes \\ %{"four_eyes" => "boolean"}) do
    call = %{"function" => @required, "args" => %{"node_id" => target}, "writes" => writes}
    node("eyes", "SERVICE_TASK", %{"module_call" => call})
  end

  defp record(id \\ "self") do
    call = %{"function" => @record, "args" => %{"node_id" => %{"const" => "approve"}}}
    node(id, "SERVICE_TASK", %{"module_call" => call})
  end

  defp post do
    node("post", "SERVICE_TASK", %{
      "module_call" => %{
        "function" => @post,
        "args" => %{
          "note" => %{"var" => "n"},
          "posting" => %{"const" => PFx.posting("receipt", "a", "5")}
        }
      }
    })
  end

  defp gate(id \\ "eyes_gate"), do: node(id, "EXCLUSIVE_GATEWAY")

  defp edge({source, target}),
    do: %{"id" => "#{source}-#{target}", "source" => source, "target" => target}

  defp edge({source, target, :default}),
    do: Map.put(edge({source, target}), "is_default", true)

  defp edge({source, target, condition}),
    do: Map.put(edge({source, target}), "condition", condition)

  defp graph(nodes, edges) do
    %{
      "nodes" => [node("start", "START")] ++ nodes ++ [node("end", "END")],
      "edges" => Enum.map(edges, &edge/1)
    }
  end

  @on "variables.four_eyes == true"

  defp standard(submit_node \\ nil, approve_node \\ nil) do
    graph(
      [submit_node || submit(), eyes(), gate(), approve_node || approve(), record(), post()],
      [
        {"start", "submit"},
        {"submit", "eyes"},
        {"eyes", "eyes_gate"},
        {"eyes_gate", "approve", @on},
        {"eyes_gate", "self", :default},
        {"approve", "post"},
        {"self", "post"},
        {"post", "end"}
      ]
    )
  end

  # A copy whose OFF branch posts without recording a self-approval.
  defp no_record(submit_node \\ nil) do
    graph([submit_node || submit(), eyes(), gate(), approve(), post()], [
      {"start", "submit"},
      {"submit", "eyes"},
      {"eyes", "eyes_gate"},
      {"eyes_gate", "approve", @on},
      {"eyes_gate", "post", :default},
      {"approve", "post"},
      {"post", "end"}
    ])
  end

  # ── helpers ──────────────────────────────────────────────────────────────────────────────

  defp tenant!(slug) do
    ctx = PFx.case!(slug, [])
    Map.put(ctx, :other, TokenMintFixture.role_holder!(ctx.schema, ["TENANT_ADMIN"]))
  end

  defp activate(ctx, graph) do
    {:ok, draft} =
      Definitions.create(
        %{name: Fx.unique("t3048"), version: "1.0", graph: graph, created_by: ctx.completer.id},
        prefix: ctx.schema
      )

    activator =
      Activator.from_auth_context(
        %{user_id: ctx.completer.id, roles: ["TENANT_ADMIN"], credential: :oidc},
        false
      )

    Definitions.activate(draft.id, prefix: ctx.schema, activator: activator)
  end

  defp activate!(ctx, graph) do
    {:ok, %{definition: definition}} = activate(ctx, graph)
    definition
  end

  defp switch!(ctx, definition, four_eyes) do
    Repo.insert!(
      %ApprovalRuleSetting{
        definition_name: definition.name,
        node_id: "approve",
        four_eyes: four_eyes,
        changed_by: ctx.completer.id,
        changed_at: DateTime.utc_now(),
        reason: "T-3048"
      },
      prefix: ctx.schema,
      on_conflict: {:replace, [:four_eyes, :changed_at]},
      conflict_target: [:definition_name, :node_id]
    )
  end

  defp start!(ctx, definition) do
    {:ok, %{instance_id: id}} =
      Engine.create(
        %{
          definition_id: definition.id,
          initial_variables: %{"n" => "posted"},
          actor_id: ctx.completer.id,
          idempotency_key: Fx.unique("t3048-start")
        },
        prefix: ctx.schema,
        module_start: true
      )

    id
  end

  # An instance of `graph` with the switch stored as `four_eyes`, waiting on its first task.
  defp instance!(ctx, graph, four_eyes) do
    definition = activate!(ctx, graph)
    switch!(ctx, definition, four_eyes)
    {definition, start!(ctx, definition)}
  end

  defp complete(ctx, instance_id, user, credential \\ :oidc, output \\ %{}) do
    task = Fx.pending_task!(ctx.schema, instance_id)

    Engine.complete_task(
      task.id,
      %{
        output_variables: output,
        actor_id: user.id,
        idempotency_key: Fx.unique("t3048-complete")
      },
      prefix: ctx.schema,
      credential: credential
    )
  end

  defp projection(ctx, id),
    do: Repo.get_by!(InstanceProjection, [instance_id: id], prefix: ctx.schema)

  defp waiting_on(ctx, id), do: Fx.pending_task!(ctx.schema, id).node_id

  defp self_rows(ctx), do: Fx.audit_rows(ctx.schema, "task.self_approved")

  defp refusal_details(ctx),
    do:
      ctx.schema |> Fx.audit_rows("entity_write.refused") |> Enum.map(& &1.after_state["detail"])

  defp assert_posted(ctx), do: assert({1, 1, 1, 1} = PFx.ledger_counts(ctx.schema))
  defp assert_nothing_posted(ctx), do: assert({0, 0, 0, 0} = PFx.ledger_counts(ctx.schema))

  defp codes({:error, {:platform_calls_invalid, violations}}),
    do: Enum.map(violations, &{&1.node_id, &1.code})

  # ── the activation fence ─────────────────────────────────────────────────────────────────

  describe "AP-1 a version whose posting is reachable without an approval is refused" do
    setup do: %{ctx: PFx.case!("t3048-fence", [])}

    test "the design's shape and a one-approval shape are switched on", %{ctx: ctx} do
      assert {:ok, %{definition: definition}} = activate(ctx, standard())
      assert definition.activated_by["module_functions"] == [@required, @record, @post]

      one =
        graph([approve(%{"distinct_from" => []}), post()], [
          {"start", "approve"},
          {"approve", "post"},
          {"post", "end"}
        ])

      assert {:ok, _} = activate(ctx, one)
    end

    test "no approval at all, or a task without the entry's permission", %{ctx: ctx} do
      missing = [{"post", :module_call_approval_path_missing}]

      bare = graph([post()], [{"start", "post"}, {"post", "end"}])
      assert codes(activate(ctx, bare)) == missing

      for task <- [submit(), submit(%{"required_permission" => "FxlpRead"})] do
        copy =
          graph([task, post()], [{"start", "submit"}, {"submit", "post"}, {"post", "end"}])

        assert codes(activate(ctx, copy)) == missing
      end
    end

    test "one branch around the approval is enough to refuse", %{ctx: ctx} do
      bypass =
        graph([submit(), gate(), approve(), post()], [
          {"start", "submit"},
          {"submit", "eyes_gate"},
          {"eyes_gate", "approve", @on},
          {"eyes_gate", "post", :default},
          {"approve", "post"},
          {"post", "end"}
        ])

      assert codes(activate(ctx, bypass)) == [{"post", :module_call_approval_path_missing}]
    end

    test "the four-eyes step counts only through its gateway and about an approval node",
         %{ctx: ctx} do
      missing = [{"post", :module_call_approval_path_missing}]

      # The approval task comes AFTER the posting: the step alone, without a gateway, is none.
      no_gateway =
        graph([submit(), eyes(), post(), approve()], [
          {"start", "submit"},
          {"submit", "eyes"},
          {"eyes", "post"},
          {"post", "approve"},
          {"approve", "end"}
        ])

      assert Enum.filter(codes(activate(ctx, no_gateway)), &(&1 in missing)) == missing

      about_submit =
        update_in(no_record(), ["nodes"], fn nodes ->
          Enum.map(nodes, fn
            %{"id" => "eyes"} -> eyes(%{"const" => "submit"})
            other -> other
          end)
        end)

      assert codes(activate(ctx, about_submit)) == missing

      # A second way into the gateway, around the four-eyes step.
      around =
        graph([submit(), gate("first"), eyes(), gate(), approve(), post()], [
          {"start", "submit"},
          {"submit", "first"},
          {"first", "eyes", @on},
          {"first", "eyes_gate", :default},
          {"eyes", "eyes_gate"},
          {"eyes_gate", "approve", @on},
          {"eyes_gate", "post", :default},
          {"approve", "post"},
          {"post", "end"}
        ])

      assert codes(activate(ctx, around)) == missing
    end

    test "a core call takes a const and declares its outputs", %{ctx: ctx} do
      with_eyes = fn replacement ->
        update_in(standard(), ["nodes"], fn nodes ->
          Enum.map(nodes, fn
            %{"id" => "eyes"} -> replacement
            other -> other
          end)
        end)
      end

      from_variable = codes(activate(ctx, with_eyes.(eyes(%{"var" => "n"}))))
      assert {"eyes", :module_call_arg_source_invalid} in from_variable

      for writes <- [nil, %{}, %{"other" => "boolean"}, %{"four_eyes" => "string"}] do
        refused = codes(activate(ctx, with_eyes.(eyes(%{"const" => "approve"}, writes))))
        assert {"eyes", :module_call_writes_unsupported} in refused
      end
    end

    # T-3451: the core outputs are engine-owned too, so a name a person writes is refused here;
    # otherwise the version would be switched on and that completion refused for ever.
    test "a core output is no name a human task of the graph may write", %{ctx: ctx} do
      for attributes <- [
            %{"completer_inputs" => ["four_eyes"]},
            %{"form_schema" => %{"properties" => %{"four_eyes" => %{"type" => "boolean"}}}}
          ] do
        refused = codes(activate(ctx, standard(submit(attributes))))

        assert {"eyes", :module_call_writes_unsupported} in refused, inspect(attributes)

        assert {:ok, %Graph{nodes: nodes}} = Graph.from_map(standard(submit(attributes)))
        eyes = Enum.find(nodes, &(&1.id == "eyes"))

        assert [%{code: :module_call_writes_unsupported}] =
                 ModuleCalls.output_violations(eyes, nodes),
               inspect(attributes)
      end
    end

    test "a core step beside human tasks that name other fields is switched on", %{ctx: ctx} do
      attributes = %{
        "completer_inputs" => ["comment"],
        "form_schema" => %{"properties" => %{"comment" => %{"type" => "string"}}}
      }

      assert {:ok, _} = activate(ctx, standard(submit(attributes)))
    end

    test "a platform_call cannot name a core entry", %{ctx: ctx} do
      PlatformTenantFixture.pin!(ctx.tenant.tenant_id)

      node = %Graph.Node{
        id: "p",
        node_type: :SERVICE_TASK,
        attributes: %{
          "platform_call" => %{
            "function" => @record,
            "args" => %{"node_id" => %{"const" => "approve"}}
          }
        }
      }

      assert [%{code: :platform_call_function_unknown}] =
               PlatformCalls.violations(node, [node], ctx.schema, nil, nil)
    end

    test "a core call asks no permission" do
      {:ok, %Graph{nodes: nodes}} = Graph.from_map(standard())
      assert ModuleCalls.required_permissions(nodes) == [:FxlpPost]
    end
  end

  # ── four eyes on the gateway ─────────────────────────────────────────────────────────────

  describe "AP-2 the gateway follows the parameter" do
    test "OFF: the submitter's completion records the self-approval and posts at once" do
      ctx = tenant!("t3048-off")
      {definition, id} = instance!(ctx, standard(), false)
      submit_task = Fx.pending_task!(ctx.schema, id)

      assert {:ok, %{instance_status: :completed, variables: %{"four_eyes" => false}}} =
               complete(ctx, id, ctx.completer)

      assert_posted(ctx)
      assert [row] = self_rows(ctx)
      assert row.actor_id == ctx.completer.id
      assert row.resource_type == "task"
      assert row.resource_id == submit_task.id

      assert %{
               "note" => "self-approved, four-eyes off",
               "four_eyes" => "off",
               "node_id" => "approve",
               "same_person_as" => ["submit"]
             } = row.after_state

      assert row.after_state["definition_name"] == definition.name
      assert is_binary(row.after_state["setting_changed_at"])

      assert {:ok, %{instance_state: state}} =
               Engine.Reconstruction.reconstruct_instance(id, prefix: ctx.schema)

      assert state.status == :completed
      assert state.variables == projection(ctx, id).variables
      assert length(self_rows(ctx)) == 1
    end

    # T-3457: the activator is `ctx.completer`; the person who submits is somebody else.
    test "OFF: the record and the posting name the person, not the activator" do
      ctx = tenant!("t3457-self")
      {_definition, id} = instance!(ctx, standard(), false)

      assert {:ok, %{instance_status: :completed}} = complete(ctx, id, ctx.other)

      assert [row] = self_rows(ctx)
      assert row.actor_id == ctx.other.id

      %{rows: rows} =
        Repo.query!(~s(SELECT actor_id::text, subject_id::text FROM "#{ctx.schema}".ledger_entry))

      assert rows == [[ctx.other.id, ctx.completer.id]]
    end

    test "ON: the instance waits, the submitter is refused, another person posts" do
      ctx = tenant!("t3048-on")
      {_definition, id} = instance!(ctx, standard(), true)

      assert {:ok, %{current_nodes: ["approve"]}} = complete(ctx, id, ctx.completer)
      assert projection(ctx, id).variables["four_eyes"] == true
      assert_nothing_posted(ctx)

      assert {:error, :separation_of_duties} = complete(ctx, id, ctx.completer)
      assert_nothing_posted(ctx)

      assert {:ok, %{instance_status: :completed}} = complete(ctx, id, ctx.other)
      assert_posted(ctx)
      assert self_rows(ctx) == []
    end

    test "a service user never self-approves, whatever the tenant switched" do
      for credential <- [:api_token, nil, :system_self_approval, :shared_access] do
        ctx = tenant!("t3048-svc")
        {_definition, id} = instance!(ctx, standard(), false)

        assert {:ok, %{current_nodes: ["approve"]}} =
                 complete(ctx, id, ctx.completer, credential)

        assert projection(ctx, id).variables["four_eyes"] == true

        assert {:error, :separation_of_duties} =
                 complete(ctx, id, ctx.completer, :api_token)

        assert_nothing_posted(ctx)
        assert self_rows(ctx) == []
      end
    end

    test "a submitter without the approval permission is sent to the approver" do
      ctx = tenant!("t3048-noperm")
      {_definition, id} = instance!(ctx, standard(), false)

      assert {:ok, %{current_nodes: ["approve"]}} = complete(ctx, id, ctx.user)
      assert_nothing_posted(ctx)
      assert self_rows(ctx) == []
    end

    test "switched OFF while waiting: the submitter completes the approval and it posts" do
      ctx = tenant!("t3048-live")
      {definition, id} = instance!(ctx, standard(), true)
      assert {:ok, %{current_nodes: ["approve"]}} = complete(ctx, id, ctx.completer)

      switch!(ctx, definition, false)

      assert {:ok, %{instance_status: :completed}} = complete(ctx, id, ctx.completer)
      assert_posted(ctx)
      assert [%{after_state: %{"node_id" => "approve"}}] = self_rows(ctx)
    end
  end

  # ── the run-time twin ────────────────────────────────────────────────────────────────────

  describe "AP-3 the posting checks the approval again" do
    test "record_self_approval refuses when four eyes is ON, whatever routed there" do
      ctx = tenant!("t3048-routed")

      # The copy reads the gateway backwards: ON goes to the self-approval.
      bent =
        update_in(standard(), ["edges"], fn edges ->
          Enum.map(edges, fn
            %{"target" => "approve", "source" => "eyes_gate"} = e -> %{e | "target" => "self"}
            %{"target" => "self"} = e -> %{e | "target" => "approve"}
            other -> other
          end)
        end)

      {_definition, id} = instance!(ctx, bent, true)

      assert {:error, {:entity_write_refused, 0, :write_not_permitted}} =
               complete(ctx, id, ctx.completer)

      assert waiting_on(ctx, id) == "submit"
      assert refusal_details(ctx) == ["four_eyes_required"]
      assert self_rows(ctx) == []
      assert_nothing_posted(ctx)
    end

    test "an OFF branch without the record posts nothing" do
      ctx = tenant!("t3048-norecord")
      {_definition, id} = instance!(ctx, no_record(), false)

      assert {:error, {:entity_write_refused, 0, :write_not_permitted}} =
               complete(ctx, id, ctx.completer)

      assert waiting_on(ctx, id) == "submit"
      assert refusal_details(ctx) == ["approval_missing"]
      assert_nothing_posted(ctx)
    end

    test "a submit task that carries the permission is never its own approval" do
      ctx = tenant!("t3048-selfsubmit")
      copy = no_record(submit(%{"required_permission" => "FxlpPost"}))
      {_definition, id} = instance!(ctx, copy, false)

      assert {:error, {:entity_write_refused, 0, :write_not_permitted}} =
               complete(ctx, id, ctx.completer)

      assert refusal_details(ctx) == ["approval_missing"]
      assert_nothing_posted(ctx)
    end

    test "a copy without distinct_from: the submitter's approval posts nothing" do
      ctx = tenant!("t3048-nodistinct")
      copy = standard(nil, approve(%{"distinct_from" => []}))
      {_definition, id} = instance!(ctx, copy, true)
      assert {:ok, _} = complete(ctx, id, ctx.completer)

      assert {:error, {:entity_write_refused, 0, :write_not_permitted}} =
               complete(ctx, id, ctx.completer)

      assert refusal_details(ctx) == ["approval_missing"]
      assert waiting_on(ctx, id) == "approve"
      assert_nothing_posted(ctx)

      assert {:ok, %{instance_status: :completed}} = complete(ctx, id, ctx.other)
      assert_posted(ctx)
    end

    test "an approval of an earlier round does not carry a later submission" do
      ctx = tenant!("t3048-stale")

      rework =
        graph([submit(), eyes(), gate(), approve(), gate("decision"), post()], [
          {"start", "submit"},
          {"submit", "eyes"},
          {"eyes", "eyes_gate"},
          {"eyes_gate", "approve", @on},
          {"eyes_gate", "post", :default},
          {"approve", "decision"},
          {"decision", "submit", "variables.again == true"},
          {"decision", "post", :default},
          {"post", "end"}
        ])

      {definition, id} = instance!(ctx, rework, true)
      assert {:ok, _} = complete(ctx, id, ctx.completer)

      assert {:ok, %{current_nodes: ["submit"]}} =
               complete(ctx, id, ctx.other, :oidc, %{"again" => true})

      switch!(ctx, definition, false)

      assert {:error, {:entity_write_refused, 0, :write_not_permitted}} =
               complete(ctx, id, ctx.completer)

      assert refusal_details(ctx) == ["approval_missing"]
      assert_nothing_posted(ctx)
    end
  end
end

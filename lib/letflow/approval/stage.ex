defmodule Letflow.Approval.Stage do
  @moduledoc """
  T-4304 (BP-PLATFORM-39 part B1) and T-5064 (BP-PLATFORM-40 part 2B), D-253: the RUN TIME of the stages
  of an approval route.

  ## What marks a stage

  A `HUMAN_TASK` node with the attribute `approval_route`: `true` means the module that owns the
  definition (`process_definitions.owner_module` of the instance's pinned definition; a tenant's copy
  carries none, so the module of the standard it is or was bound to,
  `Letflow.Definitions.Bindings.module_of_copy/2`); a non-empty
  string names a module (so a tenant-authored definition can use a module's route). Anything else is
  not a stage. The route is the row of `Letflow.Approval.Routes` for that module, read live at each
  decision; no row or no stage = today's behaviour (the task as drawn, no decision row).

  ## Several stages, one task row

  The stages are walked in order on ONE task row. The current stage is never stored: it is derived from
  the task's `approval_decisions` rows (column `stage`, 0-based) by `Letflow.Approval.Routes.route_state/2`,
  the one place of the counting rule. When stage k is complete and k+1 exists, the same pending task is
  re-addressed to the role or person of stage k+1 (under the task row lock), so later stages have no task
  before the earlier one is complete. A person may decide at two different stages unless the later stage
  says `distinct_from_earlier`: then an approver of an earlier stage is refused there.

  A route edited while an instance runs is read live: the stored decisions are counted by their stage
  index against the new list. The task keeps its address until the next decision. If the stored decisions
  already satisfy the new list, the last stage of it is the current one, so one more decision of its
  approver completes the task (a person who already decided at that index is refused).

  ## Entry

  `address/2` (called by `Letflow.Engine.TaskActivation.insert_task_row/4`, the one place a task row is
  inserted) addresses the task to the role or person of the first stage.

  ## Decision (`decide/5`, called by `Letflow.Engine.complete_task/3` before the completion)

  Under the task row lock, then the instance row lock (the order of the completion), for the current
  stage, in this order: the caller signed in as a person (only an `:oidc` credential: a service, token,
  script or timer never decides), the caller is the stage's role holder or named person (and, under
  `distinct_from_earlier`, approved no earlier stage), the caller is not the starter of the instance
  (defect class D-11), the caller has not decided at this stage yet (409), the decision is `approve` or
  `reject`. Then one row in `approval_decisions` and `Letflow.Approval.Routes.route_state/2`: open (the
  task stays pending; the next stage is addressed, or the claim goes back to the role), rejected (the
  instance is cancelled through `Letflow.Engine.cancel_instance/3` in the same transaction; later stages
  get nothing), complete, only after the LAST stage (this transaction is rolled back; the completion runs
  and `record_completion/6` writes the row inside it).

  ## Precedence with the per-step four-eyes switch (Q7, FLAGGED to the owner)

  On a route stage the route decides who may decide; the per-step four-eyes check
  (`SeparationOfDuties.check/6` in the completion) still runs for the last approver and can only ADD
  refusals; the route never lifts one. Everywhere else the switch works as today. An assumption until the owner answers.

  ## The number

  A number is allocated only inside an entity write of a completion. An open or rejected decision never
  runs the completion, so no number is taken before the last stage completes.
  """

  import Ecto.Query

  alias Ecto.Multi
  alias Letflow.Approval.Decision
  alias Letflow.Approval.Route
  alias Letflow.Approval.Routes
  alias Letflow.Audit
  alias Letflow.Definitions.Bindings
  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.InstanceDefinitionSnapshot
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine
  alias Letflow.Engine.Task
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Identity
  alias Letflow.Repo
  alias Letflow.Tasks
  alias Letflow.TenantProvisioning

  @doc "True when the node is a HUMAN_TASK that carries a usable `approval_route` attribute."
  @spec stage_node?(Graph.t(), String.t()) :: boolean()
  def stage_node?(%Graph{nodes: nodes}, node_id) do
    case Enum.find(nodes, &(&1.id == node_id)) do
      %Graph.Node{node_type: :HUMAN_TASK, attributes: %{"approval_route" => v}} ->
        v == true or (is_binary(v) and v != "")

      _other ->
        false
    end
  end

  @doc "The route a node runs by, or `:none` (no attribute, no module, no route row or no stage)."
  @spec route_for(term(), Ecto.UUID.t(), String.t()) ::
          {:route, String.t(), [map(), ...]} | :none
  def route_for(attr, instance_id, prefix) do
    with module_id when is_binary(module_id) <- module_of(attr, instance_id, prefix),
         %Route{stages: [_ | _] = stages} <-
           Repo.get_by(Route, [module_id: module_id], prefix: prefix) do
      {:route, module_id, stages}
    else
      _none -> :none
    end
  end

  defp module_of(true, instance_id, prefix) do
    with %InstanceDefinitionSnapshot{definition_id: definition_id} <-
           Repo.get(InstanceDefinitionSnapshot, instance_id, prefix: prefix),
         %ProcessDefinition{} = definition <-
           Repo.get(ProcessDefinition, definition_id, prefix: prefix) do
      owner_of(definition, prefix)
    else
      _no_owner -> nil
    end
  end

  defp module_of(name, _instance_id, _prefix) when is_binary(name) and name != "", do: name
  defp module_of(_other, _instance_id, _prefix), do: nil

  defp owner_of(%{owner_module: owner}, _prefix) when is_binary(owner) and owner != "", do: owner
  defp owner_of(%{id: id}, prefix), do: Bindings.module_of_copy(prefix, id)

  @doc "Entry hook: addresses the task to the first stage's role or person; `attrs` unchanged when there is no route."
  @spec address(map(), String.t()) :: map()
  def address(%{approval_route: attr, instance_id: instance_id} = attrs, prefix) do
    case route_for(attr, instance_id, prefix) do
      {:route, _module, [first | _]} ->
        Map.merge(attrs, assignment(first))

      :none ->
        attrs
    end
  end

  def address(attrs, _prefix), do: attrs

  @doc """
  The role or person the route addresses `task` to now (the current stage), whoever has claimed it;
  `:none` for a node that is no route stage here.
  """
  @spec current_assignment(Graph.t(), Task.t(), String.t()) ::
          %{assignee_type: String.t(), assignee_ref: String.t()} | :none
  def current_assignment(%Graph{} = graph, %Task{} = task, prefix) do
    with true <- stage_node?(graph, task.node_id),
         {:route, _module, stages} <-
           route_for(attr(graph, task.node_id), task.instance_id, prefix) do
      assignment(Enum.at(stages, current_stage(stages, rows(task, prefix))))
    else
      _no_route -> :none
    end
  end

  @doc """
  The decision phase. Returns `:passthrough` (not a stage here: complete as drawn), `:complete` (the
  last stage is complete with this decision: run the completion), `{:ok, result}` (open or rejected, the
  decision is stored) or `{:error, reason}`.
  """
  @spec decide(Task.t(), Graph.t(), map(), atom() | nil, String.t()) ::
          :passthrough | :complete | {:ok, map()} | {:error, term()}
  def decide(%Task{} = task, %Graph{} = graph, attrs, credential, prefix) do
    result =
      Repo.transaction(fn ->
        with {:ok, locked} <- lock_task(task.id, prefix),
             {:ok, projection} <- lock_projection(locked.instance_id, prefix),
             {:route, _module, stages} <-
               route_for(attr(graph, locked.node_id), locked.instance_id, prefix),
             rows = rows(locked, prefix),
             k = current_stage(stages, rows),
             {:ok, decision} <- verify(stages, k, rows, projection, attrs, credential, prefix),
             {:ok, _row} <- insert_row(locked, k, attrs.actor_id, decision, prefix) do
          settle(stages, k, locked, projection, attrs, decision, prefix)
        else
          :none -> Repo.rollback(:passthrough)
          {:error, reason} -> Repo.rollback(reason)
        end
      end)

    case result do
      {:ok, {:ok, map}} -> {:ok, map}
      {:error, :complete} -> :complete
      {:error, :passthrough} -> :passthrough
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  The completion's own step (inside the completion transaction, after both locks): refuses unless the
  last stage is complete with this decision, and stores the decision row. `:ok` for a node that is no stage here.
  """
  @spec record_completion(Graph.t(), Task.t(), map(), term(), atom() | nil, String.t()) ::
          :ok | {:error, term()}
  def record_completion(
        %Graph{} = graph,
        %Task{} = task,
        output_variables,
        actor_id,
        credential,
        prefix
      ) do
    if stage_node?(graph, task.node_id) do
      case route_for(attr(graph, task.node_id), task.instance_id, prefix) do
        :none ->
          :ok

        {:route, _module, stages} ->
          projection =
            Repo.get_by(InstanceProjection, [instance_id: task.instance_id], prefix: prefix)

          attrs = %{actor_id: actor_id, output_variables: output_variables}
          rows = rows(task, prefix)
          k = current_stage(stages, rows)
          stage = Enum.at(stages, k)

          with {:ok, decision} <-
                 verify(stages, k, rows, projection, attrs, credential, prefix),
               {:ok, _row} <- insert_row(task, k, actor_id, decision, prefix) do
            case state(stages, rows(task, prefix)) do
              :complete ->
                if one_action?(stage) and starter?(projection, actor_id) do
                  audit!(task, actor_id, "complete", decision, 1, {k, stages}, prefix)
                  one_action_fact!(stage, projection, task, actor_id, prefix)
                end

                :ok

              _other ->
                {:error, :approval_route_changed}
            end
          end
      end
    else
      :ok
    end
  end

  @doc "`%{\"approval_outcome\" => \"approved\"}` for a stage node with a route, else `%{}` (server-set, never a submitted value)."
  @spec outcome_variables(Graph.t(), Task.t(), String.t()) :: map()
  def outcome_variables(%Graph{} = graph, %Task{} = task, prefix) do
    with true <- stage_node?(graph, task.node_id),
         {:route, _m, _s} <- route_for(attr(graph, task.node_id), task.instance_id, prefix) do
      %{"approval_outcome" => "approved"}
    else
      _no -> %{}
    end
  end

  defp attr(%Graph{nodes: nodes}, node_id) do
    case Enum.find(nodes, &(&1.id == node_id)) do
      %Graph.Node{attributes: %{"approval_route" => v}} -> v
      _other -> nil
    end
  end

  defp lock_task(task_id, prefix) do
    Task
    |> where([t], t.id == ^task_id)
    |> lock("FOR UPDATE")
    |> Repo.one(prefix: prefix)
    |> case do
      nil -> {:error, :task_not_found}
      %Task{status: :pending} = t -> {:ok, t}
      %Task{status: status} -> {:error, {:task_not_pending, status}}
    end
  end

  defp lock_projection(instance_id, prefix) do
    InstanceProjection
    |> where([p], p.instance_id == ^instance_id)
    |> lock("FOR UPDATE")
    |> Repo.one(prefix: prefix)
    |> case do
      nil -> {:error, :instance_not_found}
      %InstanceProjection{status: :active} = p -> {:ok, p}
      %InstanceProjection{status: status} -> {:error, {:instance_not_active, status}}
    end
  end

  # The checks, first failure wins, nothing written.
  defp verify(stages, k, rows, projection, attrs, credential, prefix) do
    actor = attrs.actor_id
    stage = Enum.at(stages, k)

    cond do
      credential != :oidc ->
        {:error, :approval_route_interactive_only}

      not allowed?(stage, actor, prefix) or approved_earlier?(stage, k, rows, actor) ->
        {:error, :approval_route_not_approver}

      starter_refused?(stage, projection, actor) ->
        {:error, :approval_route_starter}

      decided?(rows, k, actor) ->
        {:error, :approval_already_decided}

      true ->
        case Map.get(attrs.output_variables, "decision") do
          "approve" -> {:ok, "approve"}
          "reject" -> {:ok, "reject"}
          _other -> {:error, :invalid_decision}
        end
    end
  end

  # D-11: the starter never approves, unless the stage stores `one_action` ON (D-262 item 9: the
  # executor who is also the approver does it in ONE action; the second fact is logged by `one_action_fact!/5`).
  defp starter_refused?(stage, projection, actor),
    do: not is_nil(projection) and projection.started_by == actor and not one_action?(stage)

  defp one_action?(stage), do: Map.get(stage, "one_action") == true

  defp starter?(projection, actor), do: not is_nil(projection) and projection.started_by == actor

  # The two logged facts of a one-action approval: the start fact is the instance's own start event
  # (actor = the starter); this adds the approval fact (`approval.decided`, written by the callers) and
  # then the self-approval row in the shape of the four-eyes-off one (`task.self_approved`).
  defp one_action_fact!(stage, projection, task, actor, prefix) do
    if one_action?(stage) and starter?(projection, actor) do
      {:ok, _} =
        Multi.new()
        |> Audit.append_multi(
          :self_approved,
          %{
            actor_id: actor,
            action: "task.self_approved",
            resource_type: "task",
            resource_id: task.id,
            before_state: nil,
            after_state: %{
              "note" => "self-approved, one action (executor is approver)",
              "one_action" => "on",
              "node_id" => task.node_id,
              "same_person_as" => [actor]
            },
            trace_id: nil
          },
          prefix
        )
        |> Repo.transaction()
    end

    :ok
  end

  defp allowed?(%{"who" => %{"user_id" => user_id}}, actor, prefix),
    do: is_binary(actor) and actor == user_id and active?(actor, prefix)

  defp allowed?(%{"who" => %{"role" => role}}, actor, prefix) do
    with true <- is_binary(actor),
         {:ok, uuid} <- Ecto.UUID.cast(actor),
         true <- active?(uuid, prefix) do
      role in Tasks.resolve_principal_scope(uuid, prefix: prefix).role_names
    else
      _no -> false
    end
  end

  defp allowed?(_stage, _actor, _prefix), do: false

  defp active?(user_id, prefix) do
    with {:ok, uuid} <- Ecto.UUID.cast(user_id),
         {:ok, %{status: :active}} <- Identity.get_user(uuid, prefix: prefix) do
      true
    else
      _no -> false
    end
  end

  defp decided?(rows, k, actor), do: Enum.any?(rows, &(&1.stage == k and &1.user_id == actor))

  defp approved_earlier?(%{"distinct_from_earlier" => true}, k, rows, actor),
    do: Enum.any?(rows, &(&1.stage < k and &1.decision == "approve" and &1.user_id == actor))

  defp approved_earlier?(_stage, _k, _rows, _actor), do: false

  defp insert_row(task, k, actor, decision, prefix) do
    {:ok, tenant_id} = TenantProvisioning.tenant_id_for_schema_name(prefix)

    %Decision{
      tenant_id: tenant_id,
      instance_id: task.instance_id,
      node_id: task.node_id,
      task_id: task.id,
      stage: k,
      user_id: actor,
      decision: decision
    }
    |> Ecto.Changeset.change()
    |> Ecto.Changeset.unique_constraint(:user_id,
      name: :approval_decisions_task_stage_user_index,
      message: "already_decided"
    )
    |> Repo.insert(prefix: prefix)
    |> case do
      {:ok, row} -> {:ok, row}
      {:error, _changeset} -> {:error, :approval_already_decided}
    end
  end

  # Every decision of the task, all stages.
  defp rows(task, prefix) do
    Repo.all(
      from(d in Decision, where: d.task_id == ^task.id, order_by: d.inserted_at),
      prefix: prefix
    )
  end

  defp state(stages, rows) do
    decisions =
      for d <- rows,
          do: %{
            stage: d.stage,
            user_id: d.user_id,
            decision: if(d.decision == "approve", do: :approve, else: :reject)
          }

    Routes.route_state(stages, decisions)
  end

  # The stage a decision goes to. `:complete` before the decision only after a route edit: the last stage.
  defp current_stage(stages, rows) do
    case state(stages, rows) do
      {:at_stage, k} -> k
      {:rejected, k} -> k
      :complete -> length(stages) - 1
    end
  end

  defp settle(stages, k, task, projection, attrs, decision, prefix) do
    stage = Enum.at(stages, k)
    rows = rows(task, prefix)

    case state(stages, rows) do
      :complete ->
        Repo.rollback(:complete)

      {:at_stage, next} ->
        if next == k,
          do: release_claim(task, stage, prefix),
          else: address_task!(task, Enum.at(stages, next), prefix)

        approvals = Enum.count(rows, &(&1.stage == k and &1.decision == "approve"))
        audit!(task, attrs.actor_id, "open", decision, approvals, {k, stages}, prefix)
        one_action_fact!(stage, projection, task, attrs.actor_id, prefix)

        {:ok,
         %{
           task_id: task.id,
           instance_id: task.instance_id,
           instance_status: :active,
           task_status: :pending,
           approval: approval("open", decision, approvals, {k, stages})
         }}

      {:rejected, _at} ->
        audit!(task, attrs.actor_id, "rejected", decision, 0, {k, stages}, prefix)
        one_action_fact!(stage, projection, task, attrs.actor_id, prefix)

        case Engine.cancel_instance(
               task.instance_id,
               %{actor_id: attrs.actor_id, idempotency_key: Ecto.UUID.generate()},
               prefix: prefix
             ) do
          {:ok, _result} ->
            {:ok,
             %{
               task_id: task.id,
               instance_id: task.instance_id,
               instance_status: :cancelled,
               task_status: :cancelled,
               approval: approval("rejected", decision, 0, {k, stages})
             }}

          {:error, reason} ->
            Repo.rollback(reason)
        end
    end
  end

  defp approval(state, decision, approvals, {k, stages}) do
    %{
      "state" => state,
      "decision" => decision,
      "approvals" => approvals,
      "needed" => Enum.at(stages, k)["how_many"],
      "stage" => k,
      "stages" => length(stages)
    }
  end

  defp assignment(%{"who" => %{"role" => role}}), do: %{assignee_type: "ROLE", assignee_ref: role}

  defp assignment(%{"who" => %{"user_id" => user_id}}),
    do: %{assignee_type: "USER", assignee_ref: user_id}

  defp address_task!(task, stage, prefix) do
    task
    |> Task.assignment_changeset(assignment(stage))
    |> Repo.update!(prefix: prefix)
  end

  # A claimed role task goes back to the role, so the next approver can take it.
  defp release_claim(
         %Task{assignee_type: "USER"} = task,
         %{"who" => %{"role" => _}} = stage,
         prefix
       ),
       do: address_task!(task, stage, prefix)

  defp release_claim(_task, _stage, _prefix), do: :ok

  defp audit!(task, actor, state, decision, approvals, {k, stages}, prefix) do
    {:ok, _} =
      Multi.new()
      |> Audit.append_multi(
        :audit,
        %{
          actor_id: actor,
          action: "approval.decided",
          resource_type: "task",
          resource_id: task.id,
          before_state: nil,
          after_state: %{
            "node_id" => task.node_id,
            "stage" => k,
            "decision" => decision,
            "state" => state,
            "approvals" => approvals,
            "needed" => Enum.at(stages, k)["how_many"]
          },
          trace_id: nil
        },
        prefix
      )
      |> Repo.transaction()

    :ok
  end
end

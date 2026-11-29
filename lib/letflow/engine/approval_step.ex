defmodule Letflow.Engine.ApprovalStep do
  @moduledoc """
  The RUN TIME of the approval rules of a `module_call` (T-3048, D-204 task P4;
  `docs/design/module-process-conversion.md` section 2.3): the bodies of the two core calls
  (`Letflow.PlatformFunctions.ApprovalFamily`) and the run-time twin of the approval-path fence
  of activation (`Letflow.Definitions.ModuleCalls.approval_path_violations/1`).

  Everything is read inside the transaction of the command that entered the step, from
  engine-owned data of the tenant schema `prefix` (INV-1): the pinned graph and the definition
  name of the instance's snapshot, its completed tasks, the four-eyes setting, the audit rows the
  engine wrote, and the CREDENTIAL of that command (never a variable). This module writes
  nothing: it answers, and returns the audit attributes the engine appends.

  ## Does a second person have to approve? (`four_eyes_required/1`)

  `false` only when ALL hold; anything else, a read failure included, is `true` (fails closed):

    1. the command's credential is `:oidc`, an interactive person. A service user, an API token, a
       script, a timer and a start never self-approve, whatever the tenant switched;
    2. the named node is a HUMAN_TASK of the pinned graph with a known tenant-scope
       `required_permission`;
    3. the person holds that permission now (what completing that task would ask of them);
    4. the effective setting of `(definition name, node id)` is OFF.

  The two old-app exceptions of `Letflow.Engine.SeparationOfDuties` (`:shared_access`,
  `:system_self_approval`) are not read here: their commands take the ON branch and the approval
  task, where that module applies them.

  ## The self-approval (`self_approval/1`)

  Refused unless `four_eyes_required/1` answers `false` at this moment: the gateway's variable is
  never trusted. It also needs a task the person completed in this instance; the audit row
  `task.self_approved` hangs on the latest of them.

  ## The evidence of an approval (`evidence/4`)

  A posting runs only when this instance holds one of, for an approval node (a HUMAN_TASK whose
  `required_permission` is the entry's permission):

    * the latest completion of that node, by a person who did NOT submit: not the completer of a
      node its `distinct_from` names, nor of a submit task (the human task(s) that lead into a
      four-eyes step asking about an approval node). A submit task is never its own approval;
    * a `task.self_approved` audit row of this instance for that node.

  Either must be no older than the latest submit completion: an approval of an earlier round does
  not carry a later submission.
  """

  import Ecto.Query

  alias Letflow.Api.Authorization
  alias Letflow.Api.TenantGrants
  alias Letflow.Audit
  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.InstanceDefinitionSnapshot
  alias Letflow.Definitions.ModuleCalls
  alias Letflow.Engine.ApprovalRuleSetting
  alias Letflow.Engine.Task
  alias Letflow.Identity
  alias Letflow.PlatformFunctions.Entry
  alias Letflow.PlatformTenant
  alias Letflow.Repo

  @self_approved_action "task.self_approved"

  @typedoc "The facts of the command that entered the step."
  @type context :: %{
          instance_id: Ecto.UUID.t(),
          graph: Graph.t(),
          node_id: String.t() | nil,
          actor_id: Ecto.UUID.t() | nil,
          credential: atom() | nil,
          prefix: String.t()
        }

  @typedoc "What `Letflow.Engine` audits for a self-approval."
  @type self_approval :: %{
          task_id: Ecto.UUID.t(),
          info: Letflow.Engine.SeparationOfDuties.self_approval()
        }

  @doc "True when a second person must approve the step `context.node_id` (see the moduledoc)."
  @spec four_eyes_required(context()) :: boolean()
  def four_eyes_required(context), do: not match?({:off, _setting}, switch(context))

  @doc """
  The self-approval of the step `context.node_id` by `context.actor_id`, or
  `{:error, :four_eyes_required | :no_completed_task}`.
  """
  @spec self_approval(context()) ::
          {:ok, self_approval()} | {:error, :four_eyes_required | :no_completed_task}
  def self_approval(context) do
    case switch(context) do
      {:off, setting} ->
        completed = completed_tasks(context.instance_id, context.prefix)

        case Enum.filter(completed, &(&1.completed_by == context.actor_id)) do
          [] ->
            {:error, :no_completed_task}

          own ->
            task = Enum.max_by(own, & &1.completed_at, DateTime)

            {:ok,
             %{
               task_id: task.id,
               info: %{
                 definition_name: setting.definition_name,
                 node_id: context.node_id,
                 same_person_as: same_person_as(context, latest_by_node(completed), task),
                 setting_changed_at: setting.changed_at
               }
             }}
        end

      :on ->
        {:error, :four_eyes_required}
    end
  end

  @doc """
  The run-time twin of the approval-path fence: `:ok` when the posting `entry` may run in this
  instance (it posts no ledger, or the instance holds an approval), else
  `{:error, :approval_missing}`.
  """
  @spec evidence(Entry.t(), Graph.t(), Ecto.UUID.t(), String.t()) ::
          :ok | {:error, :approval_missing}
  def evidence(%Entry{} = entry, %Graph{} = graph, instance_id, prefix) do
    cond do
      not ModuleCalls.posting?(entry) -> :ok
      approved?(entry, graph, instance_id, prefix) -> :ok
      true -> {:error, :approval_missing}
    end
  end

  # ── the switch ───────────────────────────────────────────────────────────────────────────

  # `{:off, setting}` only when every condition of the moduledoc holds; `:on` otherwise.
  defp switch(%{credential: :oidc, actor_id: actor_id, node_id: node_id} = context)
       when is_binary(actor_id) and is_binary(node_id) do
    with {:ok, permission} <- approval_permission(context.graph, node_id),
         true <- holds?(actor_id, permission, context.prefix),
         name when is_binary(name) and name != "" <-
           definition_name(context.instance_id, context.prefix),
         {:ok, %ApprovalRuleSetting{four_eyes: false} = setting} <-
           ApprovalRuleSetting.effective(Repo, context.prefix, name, node_id, savepoint_opts()) do
      {:off, setting}
    else
      _on_or_unreadable -> :on
    end
  end

  defp switch(_context), do: :on

  defp approval_permission(%Graph{nodes: nodes}, node_id) do
    with %Graph.Node{node_type: :HUMAN_TASK, attributes: %{"required_permission" => raw}} <-
           Enum.find(nodes, &(&1.id == node_id)),
         permission when not is_nil(permission) <-
           Enum.find(Authorization.permissions(), &(Atom.to_string(&1) == raw)),
         :tenant <- Authorization.permission_scope(permission) do
      {:ok, permission}
    else
      _no_approval_node -> :error
    end
  end

  # The check of a task's `required_permission` (`Letflow.Tasks`), on the person's roles now.
  defp holds?(user_id, permission, prefix) do
    with {:ok, uuid} <- Ecto.UUID.cast(user_id),
         {:ok, %{status: :active}} <- Identity.get_user(uuid, prefix: prefix) do
      platform? = PlatformTenant.platform_prefix?(prefix)

      roles =
        uuid
        |> Identity.list_effective_role_names(prefix: prefix)
        |> Authorization.effective_roles(platform?)

      Authorization.has_permission_in_scope?(
        roles,
        permission,
        platform?,
        TenantGrants.load_for(roles, prefix)
      )
    else
      _unknown_or_inactive -> false
    end
  end

  defp definition_name(instance_id, prefix) do
    case Repo.get(InstanceDefinitionSnapshot, instance_id, prefix: prefix) do
      %InstanceDefinitionSnapshot{definition_name: name} -> name
      nil -> nil
    end
  end

  # The nodes the step's `distinct_from` names that the person completed last; without one, the
  # node of the task the row hangs on.
  defp same_person_as(context, latest, task) do
    named =
      context.graph
      |> distinct_from(context.node_id)
      |> Enum.filter(fn id ->
        match?(%{completed_by: by} when by == context.actor_id, Map.get(latest, id))
      end)

    if named == [], do: [task.node_id], else: Enum.sort(named)
  end

  # ── the evidence ─────────────────────────────────────────────────────────────────────────

  defp approved?(entry, graph, instance_id, prefix) do
    approvals = ModuleCalls.approval_node_ids(graph, entry.permission)
    completed = completed_tasks(instance_id, prefix)
    latest = latest_by_node(completed)
    submit_nodes = submit_nodes(graph, approvals)

    submitters = fn node_id ->
      graph
      |> distinct_from(node_id)
      |> Enum.concat(submit_nodes)
      |> Enum.uniq()
      |> Enum.flat_map(&List.wrap(Map.get(latest, &1)))
    end

    by_another_person? =
      Enum.any?(approvals, fn node_id ->
        case Map.get(latest, node_id) do
          %{completed_by: by} = approval when is_binary(by) ->
            submitted = submitters.(node_id)

            not Enum.any?(submitted, &(&1.completed_by == by)) and
              not_older?(approval, submitted)

          _not_completed ->
            false
        end
      end)

    by_another_person? or self_approved?(approvals, completed, submitters, prefix)
  end

  defp self_approved?(approvals, completed, submitters, prefix) do
    by_id = Map.new(completed, &{&1.id, &1})
    task_ids = Map.keys(by_id)

    rows =
      from(a in Audit.Entry,
        where:
          a.action == @self_approved_action and a.resource_type == "task" and
            a.resource_id in ^task_ids,
        select: {a.resource_id, a.after_state}
      )
      |> Repo.all(prefix: prefix)

    Enum.any?(rows, fn
      {task_id, %{"node_id" => node_id}} ->
        MapSet.member?(approvals, node_id) and
          not_older?(Map.fetch!(by_id, task_id), submitters.(node_id))

      _other_row ->
        false
    end)
  end

  defp not_older?(%{completed_at: at}, submitted),
    do: Enum.all?(submitted, &(DateTime.compare(at, &1.completed_at) != :lt))

  # The human tasks that lead into a four-eyes step asking about one of `approvals`: walked back
  # from the step through every node that is not a human task.
  defp submit_nodes(%Graph{nodes: nodes, edges: edges} = graph, approvals) do
    human = for %Graph.Node{node_type: :HUMAN_TASK, id: id} <- nodes, into: MapSet.new(), do: id
    incoming = Enum.group_by(edges, & &1.target, & &1.source)

    steps =
      for {node, target} <- ModuleCalls.four_eyes_steps(graph),
          MapSet.member?(approvals, target),
          do: node.id

    walk_back(steps, MapSet.new(steps), incoming, human, [])
  end

  defp walk_back([], _seen, _incoming, _human, found), do: found

  defp walk_back([id | queue], seen, incoming, human, found) do
    sources = incoming |> Map.get(id, []) |> Enum.uniq() |> Enum.reject(&MapSet.member?(seen, &1))
    {tasks, others} = Enum.split_with(sources, &MapSet.member?(human, &1))

    walk_back(
      others ++ queue,
      Enum.into(sources, seen),
      incoming,
      human,
      tasks ++ found
    )
  end

  # ── the shared reads ─────────────────────────────────────────────────────────────────────

  defp distinct_from(%Graph{nodes: nodes}, node_id) do
    case Enum.find(nodes, &(&1.id == node_id)) do
      %Graph.Node{attributes: %{"distinct_from" => list}} when is_list(list) ->
        Enum.filter(list, &is_binary/1)

      _no_pair ->
        []
    end
  end

  defp completed_tasks(instance_id, prefix) do
    from(t in Task,
      where: t.instance_id == ^instance_id and t.status == :completed,
      select: %{
        id: t.id,
        node_id: t.node_id,
        completed_by: t.completed_by,
        completed_at: t.completed_at
      }
    )
    |> Repo.all(prefix: prefix)
  end

  defp latest_by_node(completed) do
    completed
    |> Enum.group_by(& &1.node_id)
    |> Map.new(fn {node_id, rows} ->
      {node_id, Enum.max_by(rows, & &1.completed_at, DateTime)}
    end)
  end

  defp savepoint_opts, do: if(Repo.in_transaction?(), do: [mode: :savepoint], else: [])
end

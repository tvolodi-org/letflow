defmodule Letflow.Modules.Stock.VoicePostGuard do
  @moduledoc """
  T-3581 (POST BY VOICE part B, owner D-232 / D-234; design `docs/voice-panel-first-use.md` section 12
  step 4): the checks the SERVER makes itself before `Letflow.Modules.Stock.VoicePost` completes the
  pending `post` task of a confirmed command. Voice adds these checks to the engine's own and removes
  none.

  `check/4` answers `:ok` only when ALL hold, read from storage (nothing comes from the request):

    * the caller holds the approval right (`ctx.can_approve`, resolved from the sign-in);
    * the task is pending, is the node `post`, and belongs to an ACTIVE instance whose `document_id`
      variable is the document being posted;
    * the instance was started by the caller (the OWN instance; another person's document is never
      completed by voice);
    * the node `post` of the instance's frozen graph names no `distinct_from` (it needs no second
      person). The engine would also refuse the same person on such a node, but an older company's
      pinned definition can differ from today's, so voice does not lean on it: a document that waits
      for a second person is NEVER approved by voice (the four-eyes rule ON keeps its meaning), also
      where the tenant switched the rule OFF.

  A refusal is `{:error, reason}` with `reason` one of `"post_not_permitted"`, `"task_not_postable"`,
  `"not_own_instance"`, `"waits_for_approval"`. Never a crash: an unreadable graph refuses
  (`"waits_for_approval"`, fail closed).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.InstanceDefinitionSnapshot
  alias Letflow.Engine
  alias Letflow.Engine.Task
  alias Letflow.Modules.Stock.Documents.Kinds
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Repo

  @spec check(String.t(), String.t(), String.t(), %{
          required(:actor_id) => term(),
          required(:can_approve) => term()
        }) ::
          :ok | {:error, String.t()}
  def check(prefix, document_id, task_id, ctx) do
    with :ok <- right(ctx),
         {:ok, task, instance} <- load(prefix, document_id, task_id),
         :ok <- own(instance, ctx),
         :ok <- single_person(prefix, task) do
      :ok
    end
  end

  defp right(%{can_approve: true}), do: :ok
  defp right(_), do: {:error, "post_not_permitted"}

  defp load(prefix, document_id, task_id) do
    query =
      from(t in Task,
        join: p in InstanceProjection,
        on: p.instance_id == t.instance_id,
        where:
          t.id == ^task_id and t.status == :pending and t.node_id == "post" and
            p.status == :active and fragment("?->>'document_id' = ?", p.variables, ^document_id),
        select: {t, p.started_by}
      )

    case Repo.one(query, prefix: prefix) do
      {%Task{} = task, started_by} -> {:ok, task, started_by}
      _ -> {:error, "task_not_postable"}
    end
  end

  defp own(started_by, %{actor_id: actor_id})
       when is_binary(started_by) and is_binary(actor_id) do
    if String.downcase(started_by) == String.downcase(actor_id),
      do: :ok,
      else: {:error, "not_own_instance"}
  end

  defp own(_started_by, _ctx), do: {:error, "not_own_instance"}

  defp single_person(prefix, %Task{instance_id: instance_id, node_id: node_id}) do
    with %InstanceDefinitionSnapshot{graph: graph_map} <-
           Repo.get(InstanceDefinitionSnapshot, instance_id, prefix: prefix),
         {:ok, %Graph{nodes: nodes}} <- Engine.build_graph(graph_map),
         %{attributes: attributes} <- Enum.find(nodes, &(&1.id == node_id)) do
      case attributes do
        %{"distinct_from" => [_ | _]} -> {:error, "waits_for_approval"}
        _ -> :ok
      end
    else
      _ -> {:error, "waits_for_approval"}
    end
  end

  @doc """
  T-4084: does the `post` node of the active (else the latest stamped) definition of document kind `kind` name `distinct_from`
  (a second person is needed)? Anything unreadable answers `true` (fail closed).
  """
  @spec four_eyes_on?(String.t(), term()) :: boolean()
  def four_eyes_on?(prefix, kind) do
    with %{definition: name} when is_binary(name) <- Kinds.get(kind),
         %{graph: graph} <-
           Repo.one(
             from(d in Letflow.Definitions.ProcessDefinition,
               where: d.name == ^name and is_nil(d.archived_at),
               order_by: [desc: d.status == :active, desc: d.created_at],
               limit: 1
             ),
             prefix: prefix
           ),
         %{"attributes" => attributes} <-
           Enum.find(graph["nodes"] || [], &(&1["id"] == "post")) do
      match?(%{"distinct_from" => [_ | _]}, attributes)
    else
      _ -> true
    end
  rescue
    _ -> true
  end
end

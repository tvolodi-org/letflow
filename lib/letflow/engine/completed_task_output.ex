defmodule Letflow.Engine.CompletedTaskOutput do
  @moduledoc """
  The SAVED completion values of a COMPLETED task of ONE instance (T-3455; decision 0094,
  amendment of 2026-11-30 on the module family, part A: a person's value reaches a write only
  through saved data).

  The read answers for the task row of `instance_id` and `node_id` in `prefix` -- the tenant's own
  schema -- and returns the row's `output_variables` cut to the task's DECLARED FORM KEYS (the
  `properties` of the form schema the task was activated with). A key the task's form does not
  declare is not returned, so the other variables of a completion (the ones a person may write
  beside the form) never reach a handler through this read.

  The rules:

    * the instance is the caller's own: another instance of the same tenant and every task of
      another tenant are out of reach (INV-1, INV-5). The tenant is the prefix, never an argument;
    * the task must be COMPLETED: a pending or a cancelled task answers `{:error, :not_completed}`,
      an unknown node id answers `{:error, :not_found}`;
    * only a HUMAN_TASK has a task row, so the node names a human task;
    * a value whose variable name carries a restriction label (decision 0062) is NOT returned:
      the platform cannot know the restriction set of the handler's own target, so it hands over
      no labelled value (the rule the arguments of a call follow);
    * the read takes no lock and writes nothing: a fact read is data, never authority, and it may
      be stale at commit.

  This module reads the `tasks` and `instance_projections` tables of the tenant's schema and
  nothing else.
  """

  alias Letflow.Engine.Task
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Repo

  import Ecto.Query

  @typedoc "The closed reasons of a refusal."
  @type error :: :not_found | :not_completed

  @doc """
  The saved form values of the completed task of `node_id`, or the closed reason.
  """
  @spec read(Ecto.UUID.t(), String.t(), String.t()) :: {:ok, map()} | {:error, error()}
  def read(instance_id, node_id, prefix)
      when is_binary(instance_id) and is_binary(node_id) and is_binary(prefix) do
    case task_row(instance_id, node_id, prefix) do
      {:ok, %Task{} = task} -> {:ok, form_values(task, labels(instance_id, prefix))}
      {:ok, :not_completed} -> {:error, :not_completed}
      :error -> {:error, :not_found}
    end
  end

  def read(_instance_id, _node_id, _prefix), do: {:error, :not_found}

  # The LAST completed task of that node: a loop activates the node again, and the newest
  # completion is the one a step that follows it reads. A node with no completed task answers
  # its pending (or cancelled) row, so the caller can tell "not completed" from "no such task".
  defp task_row(instance_id, node_id, prefix) do
    case completed_task(instance_id, node_id, prefix) do
      nil ->
        case open_task(instance_id, node_id, prefix) do
          nil -> :error
          _row -> {:ok, :not_completed}
        end

      task ->
        {:ok, task}
    end
  end

  defp completed_task(instance_id, node_id, prefix) do
    Task
    |> where([t], t.instance_id == ^instance_id and t.node_id == ^node_id)
    |> where([t], t.status == :completed)
    |> order_by([t], desc: t.completed_at, desc: t.inserted_at)
    |> limit(1)
    |> Repo.one(prefix: prefix)
  end

  defp open_task(instance_id, node_id, prefix) do
    Task
    |> where([t], t.instance_id == ^instance_id and t.node_id == ^node_id)
    |> where([t], t.status != :completed)
    |> limit(1)
    |> Repo.one(prefix: prefix)
  end

  # The DECLARED form keys of the task: the properties of the form schema the task was activated
  # with. A task with no form has none, so it answers an empty map.
  defp form_values(%Task{form_schema: form_schema, output_variables: output_variables}, labels) do
    values = if is_map(output_variables), do: output_variables, else: %{}

    values
    |> Map.take(form_keys(form_schema))
    |> Map.reject(fn {key, _value} -> Map.get(labels, key, []) != [] end)
  end

  defp form_keys(form_schema) when is_map(form_schema) do
    case Map.get(form_schema, "properties") do
      properties when is_map(properties) -> Map.keys(properties)
      _other -> []
    end
  end

  defp form_keys(_form_schema), do: []

  # The restriction labels of the instance's variables (decision 0062). A value whose NAME
  # carries a label is not returned: the platform cannot know the restriction set of the
  # handler's own target, so it hands over no labelled value.
  defp labels(instance_id, prefix) do
    case Repo.get_by(InstanceProjection, [instance_id: instance_id], prefix: prefix) do
      %InstanceProjection{variable_labels: labels} when is_map(labels) -> labels
      _absent -> %{}
    end
  end
end

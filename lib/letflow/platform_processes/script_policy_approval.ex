defmodule Letflow.PlatformProcesses.ScriptPolicyApproval do
  @moduledoc """
  The second-holder approval of a LOOSENING change of a tenant's script policy (T-3025,
  BP-PLATFORM-04 G3; `docs/design-bp-platform-04.md` sections 4 and 8, PM answer Q2).

  ## What is loosening

  Switching the platform kill switch OFF (`kill_switch`, `value: false`) or ALLOWING the
  solo-audited rule (`solo_audited`, `value: true`). Tightening needs no approval.

  ## The rule

  The shipped process asks the starter to confirm the request (`request_node/0`) and a second
  `TenantsManage` holder to approve it (`approval_node/0`, `distinct_from` the request). The
  tenant's four-eyes switch for that step (`PUT /approval-rules/platform.set_script_policy/approve`
  in the platform tenant) lets one person do both; the engine then writes the audit row
  `task.self_approved` (`Letflow.Engine.SeparationOfDuties`).

  The pair rule of the engine compares the approver with the person who completed the REQUEST task,
  not with the person who STARTED the instance, and a task can be completed or reassigned to
  another holder. So the step body asks `evidence/3` again, from engine-owned data of the platform
  tenant: the instance holds a completed approval task that answered `approved: true`, by a person
  who holds `TenantsManage` NOW, and who is either not the starter or has the engine's
  `task.self_approved` row on that task. A graph without the approval therefore loosens nothing.

  ## Interactive completion

  The two `PUT .../script-policy/*` routes refuse an API token and so does the start
  (`Letflow.Definitions.StartPermission`); `check_completion/3` refuses one on the completion of a
  task of such a process too, with the answer of a missing task (INV-5).
  """

  import Ecto.Query

  alias Letflow.Api.Authorization
  alias Letflow.Audit
  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.InstanceDefinitionSnapshot
  alias Letflow.Definitions.PlatformCalls
  alias Letflow.Engine.Task
  alias Letflow.Identity
  alias Letflow.PlatformTenant
  alias Letflow.Repo

  @request_node "request"
  @approval_node "approve"
  @answer "approved"
  @permission :TenantsManage
  @self_approved_action "task.self_approved"

  @doc "The node id of the task the starter confirms the request in."
  @spec request_node() :: String.t()
  def request_node, do: @request_node

  @doc "The node id of the approval task."
  @spec approval_node() :: String.t()
  def approval_node, do: @approval_node

  @doc "The variable the approval task answers."
  @spec answer_key() :: String.t()
  def answer_key, do: @answer

  @doc "True when the change loosens the tenant's script policy."
  @spec loosening?(term(), term()) :: boolean()
  def loosening?("kill_switch", false), do: true
  def loosening?("solo_audited", true), do: true
  def loosening?(_setting, _value), do: false

  @doc """
  `:ok` when the instance holds an approval of a loosening change started by `starter`, else
  `{:error, :approval_missing}`. Reads the platform tenant `prefix` only.
  """
  @spec evidence(Ecto.UUID.t(), Ecto.UUID.t(), String.t()) :: :ok | {:error, :approval_missing}
  def evidence(instance_id, starter, prefix)
      when is_binary(instance_id) and is_binary(starter) and is_binary(prefix) do
    with %Task{completed_by: approver} = task when is_binary(approver) <-
           latest_approval(instance_id, prefix),
         %{@answer => true} <- task.output_variables,
         true <- holds_permission?(approver, prefix),
         true <- approver != starter or self_approved?(task.id, prefix) do
      :ok
    else
      _no_approval -> {:error, :approval_missing}
    end
  end

  def evidence(_instance_id, _starter, _prefix), do: {:error, :approval_missing}

  @doc """
  The completion rule of the task routes: `:ok` for an interactive (`:oidc`) credential, and for
  every task of a definition that needs no interactive start. Otherwise `{:error, :task_not_found}`.
  Only the platform tenant can carry such a definition. A missing task or snapshot is `:ok`: the
  completion itself answers it.
  """
  @spec check_completion(String.t(), String.t(), atom() | nil) :: :ok | {:error, :task_not_found}
  def check_completion(_task_id, _prefix, :oidc), do: :ok

  def check_completion(task_id, prefix, _credential) do
    with true <- PlatformTenant.platform_prefix?(prefix),
         {:ok, id} <- Ecto.UUID.cast(task_id),
         %Task{instance_id: instance_id} <- Repo.get(Task, id, prefix: prefix),
         %InstanceDefinitionSnapshot{graph: raw} <-
           Repo.get(InstanceDefinitionSnapshot, instance_id, prefix: prefix) do
      # An unreadable graph is refused: it cannot be shown to need no interactive person.
      case Graph.from_map(raw) do
        {:ok, %Graph{nodes: nodes}} ->
          if PlatformCalls.interactive_start_required?(nodes),
            do: {:error, :task_not_found},
            else: :ok

        _unreadable ->
          {:error, :task_not_found}
      end
    else
      _not_such_a_task -> :ok
    end
  end

  defp latest_approval(instance_id, prefix) do
    from(t in Task,
      where:
        t.instance_id == ^instance_id and t.node_id == ^@approval_node and
          t.status == :completed,
      order_by: [desc: t.completed_at, desc: t.id],
      limit: 1
    )
    |> Repo.one(prefix: prefix)
  end

  # The approver holds the permission when the step runs, from their database roles.
  defp holds_permission?(user_id, prefix) do
    case Identity.get_user(user_id, prefix: prefix) do
      {:ok, %{status: :active}} ->
        platform? = PlatformTenant.platform_prefix?(prefix)

        user_id
        |> Identity.list_effective_role_names(prefix: prefix)
        |> Authorization.effective_roles(platform?)
        |> Authorization.has_permission_in_scope?(@permission, platform?)

      _unknown_or_inactive ->
        false
    end
  end

  defp self_approved?(task_id, prefix) do
    from(a in Audit.Entry,
      where:
        a.action == @self_approved_action and a.resource_type == "task" and
          a.resource_id == ^task_id
    )
    |> Repo.exists?(prefix: prefix)
  end
end

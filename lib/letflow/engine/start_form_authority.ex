defmodule Letflow.Engine.StartFormAuthority do
  @moduledoc """
  T-3301 (the 2026-11-29 amendment of decision 0094 (b), PM ruling D-220): who may complete a
  start-form task whose values reach a platform call.

  Decision 0094 (b) lets ONE human task, the `start_form: true` one, be a start source of a
  platform call (`Letflow.Definitions.Graph.start_form_node_id/1` at activation). The start
  variables of such a definition are trusted because the START needs the calls' permissions, so
  the completion of that task needs them too, held AT THAT MOMENT: the starter may have lost the
  permission since the start, and a holder of the node's role may never have had it.

  The rule applies to every completion of a node marked `start_form: true` in a graph that
  declares a `platform_call` (broader than what activation trusts, so more is refused, never
  less). It is asked twice: of the person's roles in the database, inside the completion
  transaction (`check_completer/4`, every caller of `Letflow.Engine.complete_task/3`), and of
  the roles of the request's credential, which may be narrower (`check_request/3`).

  Fail closed: no actor, no authorization context, an unknown catalogue function, a tenant that
  is not the platform tenant or an unreadable snapshot refuses. The refusal is
  `{:error, :task_not_found}`, the answer of a missing task (INV-5). A graph whose completing node
  is not marked, or that declares no platform call, is untouched.
  """

  alias Letflow.Api.Authorization
  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.InstanceDefinitionSnapshot
  alias Letflow.Definitions.PlatformCalls
  alias Letflow.Engine.Task
  alias Letflow.Identity
  alias Letflow.PlatformTenant
  alias Letflow.Repo

  @type refusal :: {:error, :task_not_found}

  @doc """
  The variables the completion of a start-form task DERIVES from the person's values (T-3302).

  A start-form task's values reach the platform calls of the definition, so the variables the
  process derives from them (the registration's `notify_admin` and `provision_realm`) are derived
  by the SERVER at the completion, and a submitted value of either name is overwritten by the
  derived one: the person cannot decide whether a realm is made or a mail is sent.

  Only the platform tenant's registration derives anything here; every other graph derives
  nothing (`%{}`).
  """
  @spec derive_variables(Graph.t(), String.t(), map(), String.t()) :: map()
  def derive_variables(%Graph{} = graph, node_id, output_variables, prefix)
      when is_map(output_variables) do
    if PlatformTenant.platform_prefix?(prefix) and start_form?(graph, node_id) do
      case Letflow.PlatformProcesses.derive_start_form_variables(graph, output_variables) do
        nil -> %{}
        derived -> derived
      end
    else
      %{}
    end
  end

  defp start_form?(%Graph{nodes: nodes}, node_id) do
    Enum.any?(nodes, fn
      %Graph.Node{id: ^node_id, attributes: %{"start_form" => true}} -> true
      _other -> false
    end)
  end

  @doc "The database roles of `actor_id` must hold every permission the calls need."
  @spec check_completer(Graph.t(), String.t(), term(), String.t()) :: :ok | refusal()
  def check_completer(%Graph{} = graph, node_id, actor_id, prefix) do
    case required(graph, node_id) do
      :not_applicable ->
        :ok

      required ->
        with true <- PlatformTenant.platform_prefix?(prefix),
             {:ok, user_id} <- cast_user_id(actor_id) do
          roles =
            user_id
            |> Identity.list_effective_role_names(prefix: prefix)
            |> Authorization.roles_from_strings()

          decide(required, %Authorization.AccessContext{
            user_id: user_id,
            roles: roles,
            platform_tenant?: true
          })
        else
          _closed -> {:error, :task_not_found}
        end
    end
  end

  @doc """
  The roles of the request (`authorization`, the router's access context) must hold them too.
  Only the platform tenant can run a platform call, so no other tenant is read here; the
  completion transaction refuses such a graph anyway.
  """
  @spec check_request(Task.t(), String.t(), term()) :: :ok | refusal()
  def check_request(%Task{} = task, prefix, authorization) do
    if PlatformTenant.platform_prefix?(prefix),
      do: check_snapshot(task, prefix, authorization),
      else: :ok
  end

  # A missing snapshot is left to the completion transaction, which cannot complete without it.
  defp check_snapshot(task, prefix, authorization) do
    case Repo.get(InstanceDefinitionSnapshot, task.instance_id, prefix: prefix) do
      nil ->
        :ok

      snapshot ->
        with {:ok, graph} <- Graph.from_map(snapshot.graph),
             required when required != :not_applicable <- required(graph, task.node_id) do
          decide(required, authorization)
        else
          :not_applicable -> :ok
          _unreadable -> {:error, :task_not_found}
        end
    end
  rescue
    # NOT the fail-open read of the node's `required_permission`: an unread graph refuses.
    _read_error -> {:error, :task_not_found}
  end

  # The permissions the completion needs: `:not_applicable`, a list, or `:unknown_call`.
  defp required(%Graph{nodes: nodes}, node_id) do
    marked? =
      Enum.any?(nodes, fn
        %Graph.Node{id: ^node_id, attributes: %{"start_form" => true}} -> true
        _other -> false
      end)

    declared = PlatformCalls.declared_nodes(nodes)

    cond do
      not marked? or declared == [] ->
        :not_applicable

      Enum.all?(declared, fn {_node, call} -> match?({:ok, _}, PlatformCalls.entry(call)) end) ->
        PlatformCalls.required_permissions(nodes)

      true ->
        :unknown_call
    end
  end

  defp decide(permissions, %Authorization.AccessContext{roles: roles} = context)
       when is_list(permissions) and is_list(roles) do
    if Enum.all?(permissions, &(Authorization.evaluate_access(context, &1).kind == :Allow)),
      do: :ok,
      else: {:error, :task_not_found}
  end

  defp decide(_permissions, _context), do: {:error, :task_not_found}

  defp cast_user_id(actor_id) when is_binary(actor_id), do: Ecto.UUID.cast(actor_id)
  defp cast_user_id(_actor_id), do: :error
end

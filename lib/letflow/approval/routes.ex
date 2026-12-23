defmodule Letflow.Approval.Routes do
  @moduledoc """
  T-4219 (BP-PLATFORM-39 part A, owner OK D-253): the admin context behind `GET /approval-routes` and
  `PUT /approval-routes/:module`. One route per installed module; a route has 0..5 ordered stages (T-4220,
  BP-PLATFORM-40 part 2A); a stage names WHO approves (a bound role or an active person), HOW MANY different
  people (1..20), the one-action option and `distinct_from_earlier` (people who approved an earlier stage do
  not count here; default false). A save is refused with `stage_conflict` when a stage with that option names
  the same person as an earlier stage. No row is no route: today's behaviour. The route is read at run time by
  `Letflow.Approval.Stage` (T-4304, part B1), which walks all stages in order (T-5064, part 2B).

  `put_route/4` validates in this order and writes nothing before the last step: body, reason, module,
  stage shape, who-resolution (a role must be bound and have at least `how_many` holders; a person must be
  an active user of the tenant), then (only when the value changes) the row and one
  `approval_route.changed` audit entry in ONE transaction. A PUT with an empty `stages` list deletes the
  row. A PUT equal to the stored value writes nothing. The tenant comes only from `prefix` (INV-1); names
  are bound parameters (INV-7); only counts of role holders are read, never their names (INV-2).

  `stage_complete?/2` is the pure counting rule of one stage: N DIFFERENT people approve, one reject stops
  the stage at once. `route_state/2` walks all stages in order over the decisions (pure; `Letflow.Approval.Stage` calls it).
  """

  import Ecto.Query

  alias Ecto.Multi
  alias Letflow.Approval.Route
  alias Letflow.Audit
  alias Letflow.Audit.Reason
  alias Letflow.Definitions.RoleBinding
  alias Letflow.Identity.User
  alias Letflow.Modules.Installs
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @max_how_many 20
  @max_stages 5

  @type item :: %{
          module_id: String.t(),
          installed: boolean(),
          stages: [map()],
          changed_by: Ecto.UUID.t() | nil,
          changed_by_name: String.t() | nil,
          changed_at: DateTime.t() | nil,
          reason: String.t() | nil
        }

  @type actor :: %{user_id: Ecto.UUID.t(), trace_id: String.t() | nil}

  @doc "Every installed module with its route (`stages: []` when none), plus stored rows of modules no longer installed."
  @spec list(String.t()) :: [item()]
  def list(prefix) do
    installed = prefix |> installed_ids() |> MapSet.new()
    rows = Map.new(Repo.all(Route, prefix: prefix), &{&1.module_id, &1})

    ids = Enum.uniq(MapSet.to_list(installed) ++ Map.keys(rows))

    ids
    |> Enum.sort()
    |> Enum.map(&item(&1, Map.get(rows, &1), MapSet.member?(installed, &1)))
    |> with_names(prefix)
  end

  @doc "The counting rule of a stage: `:open`, `:complete` or `:rejected`. Distinct people only; one reject stops at once."
  @spec stage_complete?(map(), [%{user_id: term(), decision: :approve | :reject}]) ::
          :open | :complete | :rejected
  def stage_complete?(stage, approvals) when is_map(stage) and is_list(approvals) do
    how_many = Map.get(stage, "how_many") || Map.get(stage, :how_many) || 1

    cond do
      Enum.any?(approvals, &(&1.decision == :reject)) ->
        :rejected

      approvals
      |> Enum.filter(&(&1.decision == :approve))
      |> Enum.map(& &1.user_id)
      |> Enum.uniq()
      |> length() >= how_many ->
        :complete

      true ->
        :open
    end
  end

  @doc """
  Where a document stands on the route. Stages are walked in order; decisions of a stage after the first open
  one, and decisions of an unknown stage, are ignored; a stage with `distinct_from_earlier` drops the
  decisions of people who approved an earlier stage; one reject at stage k stops the route.
  """
  @spec route_state([map()], [
          %{stage: non_neg_integer(), user_id: term(), decision: :approve | :reject}
        ]) ::
          :no_route | {:at_stage, non_neg_integer()} | :complete | {:rejected, non_neg_integer()}
  def route_state([], _decisions), do: :no_route

  def route_state(stages, decisions) when is_list(stages) and is_list(decisions) do
    walk(Enum.with_index(stages), decisions, MapSet.new())
  end

  defp walk([], _decisions, _earlier), do: :complete

  defp walk([{stage, k} | rest], decisions, earlier) do
    here = Enum.filter(decisions, &(&1.stage == k))

    counted =
      if Map.get(stage, "distinct_from_earlier", false),
        do: Enum.reject(here, &MapSet.member?(earlier, &1.user_id)),
        else: here

    case stage_complete?(stage, counted) do
      :rejected ->
        {:rejected, k}

      :open ->
        {:at_stage, k}

      :complete ->
        approvers = for d <- here, d.decision == :approve, do: d.user_id
        walk(rest, decisions, MapSet.union(earlier, MapSet.new(approvers)))
    end
  end

  @doc "Sets, replaces or (with an empty `stages` list) clears the route of one module."
  @spec put_route(String.t(), String.t(), term(), actor()) :: {:ok, item()} | {:error, atom()}
  def put_route(prefix, module_id, body, %{user_id: _} = actor) when is_binary(module_id) do
    with {:ok, stages, reason} <- fetch_body(body),
         :ok <- check_module(prefix, module_id),
         {:ok, stages} <- check_stages(stages),
         :ok <- check_conflicts(stages),
         :ok <- resolve_who(prefix, stages),
         {:ok, item} <- do_put(prefix, module_id, stages, reason, actor) do
      {:ok, hd(with_names([item], prefix))}
    end
  end

  def put_route(_prefix, _module_id, _body, _actor), do: {:error, :invalid_body}

  defp fetch_body(%{"stages" => stages, "reason" => reason} = body)
       when is_list(stages) and map_size(body) == 2 do
    case Reason.validate(reason) do
      {:ok, trimmed} -> {:ok, stages, trimmed}
      :error -> {:error, :invalid_reason}
    end
  end

  defp fetch_body(%{"stages" => stages} = body) when is_list(stages) and map_size(body) == 1,
    do: {:error, :invalid_reason}

  defp fetch_body(_), do: {:error, :invalid_body}

  defp check_module(prefix, module_id) do
    if Installs.installed?(module_id, prefix: prefix), do: :ok, else: {:error, :unknown_module}
  end

  defp check_stages([]), do: {:ok, []}

  defp check_stages(list) when is_list(list) and length(list) > @max_stages,
    do: {:error, :too_many_stages}

  defp check_stages(list) when is_list(list) do
    Enum.reduce_while(list, {:ok, []}, fn stage, {:ok, acc} ->
      case check_stage(stage) do
        {:ok, s} -> {:cont, {:ok, [s | acc]}}
        {:error, _} = err -> {:halt, err}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      err -> err
    end
  end

  # A stage that must differ from the earlier ones cannot name a person an earlier stage already names.
  defp check_conflicts(stages) do
    stages
    |> Enum.with_index()
    |> Enum.any?(fn {stage, k} ->
      with true <- stage["distinct_from_earlier"],
           %{"user_id" => u} <- stage["who"] do
        stages
        |> Enum.take(k)
        |> Enum.any?(fn e -> person(e["who"]) == person(%{"user_id" => u}) end)
      else
        _ -> false
      end
    end)
    |> if(do: {:error, :stage_conflict}, else: :ok)
  end

  defp person(%{"user_id" => u}) when is_binary(u), do: String.downcase(u)
  defp person(_), do: nil

  defp check_stage(%{"who" => who, "how_many" => n} = stage) when is_map(who) do
    allowed = Map.keys(stage) -- ["who", "how_many", "one_action", "distinct_from_earlier"]
    one_action = Map.get(stage, "one_action", false)
    distinct = Map.get(stage, "distinct_from_earlier", false)

    cond do
      allowed != [] ->
        {:error, :invalid_stage}

      not is_boolean(one_action) ->
        {:error, :invalid_stage}

      not is_boolean(distinct) ->
        {:error, :invalid_stage}

      not valid_who?(who) ->
        {:error, :invalid_stage}

      not (is_integer(n) and n >= 1 and n <= @max_how_many) ->
        {:error, :invalid_how_many}

      Map.has_key?(who, "user_id") and n != 1 ->
        {:error, :invalid_how_many}

      true ->
        {:ok,
         %{
           "who" => who,
           "how_many" => n,
           "one_action" => one_action,
           "distinct_from_earlier" => distinct
         }}
    end
  end

  defp check_stage(_), do: {:error, :invalid_stage}

  defp valid_who?(%{"role" => r} = who) when map_size(who) == 1, do: is_binary(r) and r != ""
  defp valid_who?(%{"user_id" => u} = who) when map_size(who) == 1, do: is_binary(u)
  defp valid_who?(_), do: false

  defp resolve_who(prefix, stages) do
    Enum.reduce_while(stages, :ok, fn stage, :ok ->
      case resolve_stage(prefix, stage) do
        :ok -> {:cont, :ok}
        err -> {:halt, err}
      end
    end)
  end

  defp resolve_stage(prefix, %{"who" => %{"role" => role}, "how_many" => n}) do
    cond do
      not MapSet.member?(RoleBinding.bound_role_names(prefix: prefix), role) ->
        {:error, :unknown_role}

      Map.get(RoleBinding.member_counts([role], prefix: prefix), role, 0) < n ->
        {:error, :not_enough_holders}

      true ->
        :ok
    end
  end

  defp resolve_stage(prefix, %{"who" => %{"user_id" => uid}}) do
    with {:ok, id} <- Ecto.UUID.cast(uid),
         true <-
           Repo.exists?(from(u in User, where: u.id == ^id and u.status == :active),
             prefix: prefix
           ) do
      :ok
    else
      _ -> {:error, :unknown_user}
    end
  end

  defp do_put(prefix, module_id, stages, reason, actor) do
    result =
      Repo.transaction(fn ->
        existing =
          Repo.one(from(r in Route, where: r.module_id == ^module_id, lock: "FOR UPDATE"),
            prefix: prefix
          )

        old = if existing, do: existing.stages, else: []

        if old == stages do
          item(module_id, existing, true)
        else
          row = write!(prefix, existing, module_id, stages, reason, actor)
          audit!(prefix, row || existing, module_id, old, stages, reason, actor)
          item(module_id, row, true)
        end
      end)

    case result do
      {:ok, item} -> {:ok, item}
      {:error, reason} -> {:error, reason}
    end
  rescue
    e in [Ecto.ConstraintError, Postgrex.Error] ->
      if match?(%Postgrex.Error{postgres: %{code: :unique_violation}}, e) or
           is_struct(e, Ecto.ConstraintError),
         do: {:error, :conflict},
         else: {:error, :audit_failed}

    _other ->
      {:error, :audit_failed}
  end

  # An empty list deletes the row; the deleted row is returned to the audit call, the item shows none.
  defp write!(prefix, %Route{} = existing, _m, [], _reason, _actor) do
    Repo.delete!(existing, prefix: prefix)
    nil
  end

  defp write!(prefix, nil, module_id, stages, reason, actor) do
    {:ok, tenant_id} = TenantProvisioning.tenant_id_for_schema_name(prefix)

    Repo.insert!(
      %Route{
        tenant_id: tenant_id,
        module_id: module_id,
        stages: stages,
        changed_by: actor.user_id,
        reason: reason
      },
      prefix: prefix
    )
  end

  defp write!(prefix, %Route{} = existing, _m, stages, reason, actor) do
    existing
    |> Ecto.Changeset.change(%{stages: stages, changed_by: actor.user_id, reason: reason})
    |> Repo.update!(prefix: prefix)
  end

  defp audit!(prefix, row, module_id, old, new, reason, actor) do
    {:ok, _} =
      Multi.new()
      |> Audit.append_multi(
        :audit,
        %{
          actor_id: actor.user_id,
          action: "approval_route.changed",
          resource_type: "approval_route",
          resource_id: row.id,
          before_state: %{"module_id" => module_id, "stages" => old},
          after_state: %{"module_id" => module_id, "stages" => new, "reason" => reason},
          trace_id: Map.get(actor, :trace_id)
        },
        prefix
      )
      |> Repo.transaction()

    :ok
  end

  defp installed_ids(prefix),
    do: for(m <- Installs.list_installed(prefix: prefix), do: m.module_id)

  defp item(module_id, nil, installed) do
    %{
      module_id: module_id,
      installed: installed,
      stages: [],
      changed_by: nil,
      changed_by_name: nil,
      changed_at: nil,
      reason: nil
    }
  end

  defp item(module_id, %Route{} = r, installed) do
    %{
      module_id: module_id,
      installed: installed,
      stages: r.stages,
      changed_by: r.changed_by,
      changed_by_name: nil,
      changed_at: r.updated_at,
      reason: r.reason
    }
  end

  defp with_names(items, prefix) do
    ids = items |> Enum.map(& &1.changed_by) |> Enum.reject(&is_nil/1) |> Enum.uniq()

    names =
      try do
        Audit.user_names(ids, prefix)
      rescue
        _ -> %{}
      end

    Enum.map(items, fn i ->
      Map.put(i, :changed_by_name, i.changed_by && Map.get(names, to_string(i.changed_by)))
    end)
  end
end

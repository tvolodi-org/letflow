defmodule Letflow.Modules.Hr.HiringProcess do
  @moduledoc """
  T-4436 (HR slice H3, build task B3; design `docs/bp/hr/h3-hiring.md` sections 3 and 4): the
  hiring process. It is the BPM definition `hr_hiring` of the HR pack, five user tasks in order
  (`application`, `contract`, `hiring_order`, `deductions`, `personal_sheet`); several hirings may
  be open. The routes of `Letflow.Modules.Hr.Router` call this module after `:HrAccess` passed.

  Only the CURRENT step may be completed or marked not needed (`:step_not_current`). A completion
  needs the evidence of its step (`:step_evidence_missing`): `application` a `candidate` card
  (`employee_id`, bound to the process here and not bound to another open hiring), `contract` an
  approved `hr_contract` of the card, `hiring_order` an approved hiring order of the card,
  `deductions` the date of the statement on the card; `personal_sheet` is the officer's own word
  (the data lives on the card). A step is marked not needed with a typed reason (A-3), except the
  hiring order (`:step_required`): a hiring without it is not a hiring. A not-needed
  `application` still names the candidate, because every later step needs the card. Approving a
  hiring order completes the `hiring_order` step of the open hiring of its card
  (`order_approved/3`).

  The evidence is the card's, not this process's: a contract, order or statement made for an
  earlier (cancelled) hiring of the same card counts.

  The five steps carry `module_task` (`Letflow.Engine.WriteTargets.module_task?/1`): only this
  module starts the process, and the generic task routes answer for its tasks as for a missing
  one, so the rules above cannot be walked around.

  The state of a step is read from the instance: the engine's current node, plus the variables a
  completion writes (`<step>_state`, `<step>_reason`). The definition is activated at the first
  start by the system activator, only while every row of the name is the unmodified HR draft.
  The tenant is the `prefix` only (INV-1).
  """

  import Ecto.Query, only: [from: 2]

  require Logger

  alias Letflow.Definitions
  alias Letflow.Definitions.OwnerStamp
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Engine
  alias Letflow.Engine.Task
  alias Letflow.Modules.Hr.Cards
  alias Letflow.Modules.Hr.Hiring
  alias Letflow.Entities.Record.Latest
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Modules.ProcessActivator
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @definition "hr_hiring"
  @steps ~w(application contract hiring_order deductions personal_sheet)
  @card "hr_employee_card"
  @reason_max_bytes 500
  @list_cap 200

  @doc "The step keys, in order (also the node ids of the definition)."
  @spec steps() :: [String.t()]
  def steps, do: @steps

  @doc "Starts one hiring process; the first step is open."
  @spec start(String.t(), Ecto.UUID.t()) :: {:ok, map()} | {:error, term()}
  def start(prefix, actor) when is_binary(prefix) do
    with :ok <- ensure_active(prefix),
         attrs = %{
           definition_name: @definition,
           initial_variables: %{},
           actor_id: actor,
           idempotency_key: "hr-hiring:" <> Ecto.UUID.generate()
         },
         {:ok, %{instance_id: id}} <- Engine.create(attrs, prefix: prefix, module_start: true) do
      get(prefix, id)
    end
  end

  @doc "The hirings, newest first, at most #{@list_cap} (`truncated` says when more exist)."
  @spec list(String.t()) :: {:ok, %{items: [map()], truncated: boolean()}}
  def list(prefix) when is_binary(prefix) do
    rows = Repo.all(from(p in hirings(prefix), limit: ^(@list_cap + 1)), prefix: prefix)

    {:ok,
     %{
       items: rows |> Enum.take(@list_cap) |> Enum.map(&view/1),
       truncated: length(rows) > @list_cap
     }}
  end

  @doc "One hiring; `:not_found` for any id that is not a hiring of this tenant (INV-5)."
  @spec get(String.t(), term()) :: {:ok, map()} | {:error, :not_found}
  def get(prefix, id) when is_binary(prefix) do
    with {:ok, projection} <- fetch(prefix, id), do: {:ok, view(projection)}
  end

  @doc "Completes the current step; `attrs` holds `employee_id` for `application`, else nothing."
  @spec complete(String.t(), term(), term(), map(), Ecto.UUID.t()) ::
          {:ok, map()} | {:error, term()}
  def complete(prefix, id, "application" = step, %{"employee_id" => card_id} = attrs, actor),
    do: bind(prefix, card_id, fn -> finish(prefix, id, step, attrs, actor, "done", nil) end)

  # The labour contract (step 2, T-4440): the body IS the contract. It is written under the card's lock (one
  # contract of one card) and the step is completed after it: the evidence of the step is the approved
  # contract of the card. A refused save (the rules of `Letflow.Modules.Hr.ContractRules`) writes nothing.
  #
  # A body that carries no contract leaves the step alone: the contract of the card then has to exist and to
  # be approved already (the rule of the evidence of the step), so a step that is completed by hand behaves
  # as it did before the form of the contract existed.
  def complete(prefix, id, "contract" = step, attrs, actor)
      when is_map(attrs) and map_size(attrs) > 0 do
    with {:ok, projection} <- fetch(prefix, id),
         :ok <- check_current(projection, step),
         {:ok, card_id} <- card_of(projection) do
      bind(prefix, card_id, fn ->
        # The check above ran without the lock: another request may have completed the step since, and
        # this one must then not touch the contract of the card.
        with {:ok, locked} <- fetch(prefix, id),
             :ok <- check_current(locked, step),
             {:ok, _contract} <- Hiring.save_contract(prefix, card_id, attrs, actor) do
          finish(prefix, id, step, %{}, actor, "done", nil)
        end
      end)
    end
  end

  def complete(prefix, id, step, attrs, actor),
    do: finish(prefix, id, step, attrs, actor, "done", nil)

  @doc "Marks the current step not needed; `attrs` holds `reason` (and `employee_id` for step 1)."
  @spec not_needed(String.t(), term(), term(), map(), Ecto.UUID.t()) ::
          {:ok, map()} | {:error, term()}
  def not_needed(prefix, id, step, attrs, actor) when is_map(attrs) do
    case Map.get(attrs, "reason") do
      reason when is_binary(reason) and byte_size(reason) <= @reason_max_bytes ->
        rest = Map.delete(attrs, "reason")
        run = fn -> finish(prefix, id, step, rest, actor, "not_needed", reason) end

        cond do
          # A NUL byte cannot be stored (INV-8).
          String.contains?(reason, <<0>>) or String.trim(reason) == "" ->
            {:error, {:field_invalid, "reason"}}

          step == "application" ->
            bind(prefix, Map.get(rest, "employee_id"), run)

          true ->
            run.()
        end

      _ ->
        {:error, {:field_invalid, "reason"}}
    end
  end

  # One card is bound to one open hiring: the check and the completion run under the card's lock.
  defp bind(prefix, card_id, fun) do
    case Ecto.UUID.cast(card_id) do
      {:ok, id} -> Cards.with_card_lock(prefix, id, fun)
      :error -> fun.()
    end
  end

  # The card of the hiring (the candidate the steps 2 to 5 write on).
  defp card_of(%{variables: %{"employee_id" => card_id}}) when is_binary(card_id),
    do: {:ok, card_id}

  defp card_of(_projection), do: {:error, :step_evidence_missing}

  @doc "Completes the `hiring_order` step of the open hiring of `card_id`, when there is one."
  @spec order_approved(String.t(), String.t(), Ecto.UUID.t()) :: :ok
  def order_approved(prefix, card_id, actor) do
    q =
      from(p in hirings(prefix),
        where: p.status == :active and fragment("?->>'employee_id' = ?", p.variables, ^card_id),
        limit: 1
      )

    with %{current_nodes: ["hiring_order"], instance_id: id} <- Repo.one(q, prefix: prefix),
         {:error, reason} <- complete(prefix, id, "hiring_order", %{}, actor) do
      # The order is approved and stays so; the step can be completed by hand.
      Logger.warning("hr hiring step not completed after the order: #{inspect(reason)}")
    end

    :ok
  end

  # --- completion ------------------------------------------------------------------------------

  defp finish(prefix, id, step, attrs, actor, state, reason) do
    with {:ok, projection} <- fetch(prefix, id),
         :ok <- check_skippable(step, state),
         :ok <- check_current(projection, step),
         {:ok, extra} <- evidence(prefix, projection, step, attrs, state),
         %Task{id: task_id} <- pending_task(prefix, projection.instance_id, step) do
      output =
        extra
        |> Map.put(step <> "_state", state)
        |> Map.merge(if(reason, do: %{(step <> "_reason") => reason}, else: %{}))

      attrs = %{
        output_variables: output,
        actor_id: actor,
        idempotency_key: "hr-hiring-step:" <> Ecto.UUID.generate()
      }

      case Engine.complete_task(task_id, attrs, prefix: prefix) do
        {:ok, _} -> get(prefix, id)
        {:error, {:task_not_pending, _}} -> {:error, :step_not_current}
        {:error, _} = err -> err
      end
    else
      nil -> {:error, :step_not_current}
      {:error, _} = err -> err
    end
  end

  defp check_skippable("hiring_order", "not_needed"), do: {:error, :step_required}
  defp check_skippable(_step, _state), do: :ok

  defp check_current(%{status: :active, current_nodes: [step]}, step), do: :ok
  defp check_current(_projection, _step), do: {:error, :step_not_current}

  # `{:ok, variables to add}` or the refusal. Only `application` reads anything from the body.
  defp evidence(prefix, projection, "application", attrs, _state) do
    case attrs do
      %{"employee_id" => card_id} when map_size(attrs) == 1 and is_binary(card_id) ->
        with {:ok, %{"status" => "candidate", "record_id" => record_id}} <-
               ReadApi.lookup(prefix, card_id, [@card]),
             false <- bound_elsewhere?(prefix, record_id, projection.instance_id) do
          {:ok, %{"employee_id" => record_id}}
        else
          true -> {:error, :already_hiring}
          _ -> {:error, :step_evidence_missing}
        end

      _ ->
        {:error, {:field_invalid, "body"}}
    end
  end

  defp evidence(_prefix, _projection, _step, attrs, _state) when map_size(attrs) > 0,
    do: {:error, {:field_invalid, "body"}}

  defp evidence(_prefix, _projection, _step, _attrs, "not_needed"), do: {:ok, %{}}
  defp evidence(_prefix, _projection, "personal_sheet", _attrs, _state), do: {:ok, %{}}

  defp evidence(prefix, %{variables: %{"employee_id" => card_id}}, step, _attrs, _state) do
    if proven?(prefix, step, card_id), do: {:ok, %{}}, else: {:error, :step_evidence_missing}
  end

  defp evidence(_prefix, _projection, _step, _attrs, _state), do: {:error, :step_evidence_missing}

  defp proven?(prefix, "contract", card_id) do
    q =
      from(r in Latest,
        where:
          r.entity_type == "hr_contract" and not r.deleted and
            fragment("?->>'employee_id' = ?", r.field_values, ^card_id) and
            fragment("?->>'state' = 'approved'", r.field_values)
      )

    Repo.exists?(q, prefix: prefix)
  end

  defp proven?(prefix, "hiring_order", card_id) do
    as_employee = [card_id]

    q =
      from(r in Latest,
        where:
          r.entity_type == "hr_order" and not r.deleted and
            fragment("?->>'kind' = 'hiring'", r.field_values) and
            fragment("?->>'state' in ('approved', 'printed', 'closed')", r.field_values) and
            fragment("?->'employees' @> ?::jsonb", r.field_values, ^as_employee)
      )

    Repo.exists?(q, prefix: prefix)
  end

  defp proven?(prefix, "deductions", card_id) do
    case ReadApi.lookup(prefix, card_id, [@card]) do
      {:ok, %{"tax_deduction_statement_date" => date}} -> is_binary(date)
      _ -> false
    end
  end

  # --- reads -----------------------------------------------------------------------------------

  defp hirings(prefix) do
    # A tenant's own definition of the same name is not a hiring.
    ids =
      from(d in ProcessDefinition, where: d.name == ^@definition)
      |> Repo.all(prefix: prefix)
      |> Enum.filter(&hr_stamped?/1)
      |> Enum.map(& &1.id)

    from(p in InstanceProjection,
      where: p.definition_id in ^ids,
      order_by: [desc: p.started_at, asc: p.instance_id]
    )
  end

  defp fetch(prefix, id) do
    with {:ok, id} <- Ecto.UUID.cast(id),
         %InstanceProjection{} = projection <-
           Repo.one(from(p in hirings(prefix), where: p.instance_id == ^id), prefix: prefix) do
      {:ok, projection}
    else
      _ -> {:error, :not_found}
    end
  end

  defp bound_elsewhere?(prefix, card_id, instance_id) do
    q =
      from(p in hirings(prefix),
        where:
          p.status == :active and p.instance_id != ^instance_id and
            fragment("?->>'employee_id' = ?", p.variables, ^card_id)
      )

    Repo.exists?(q, prefix: prefix)
  end

  defp pending_task(prefix, instance_id, step) do
    Repo.one(
      from(t in Task,
        where: t.instance_id == ^instance_id and t.node_id == ^step and t.status == :pending,
        limit: 1
      ),
      prefix: prefix
    )
  end

  # Steps before the current node are over (a variable says how; without one, done), the current
  # one is `open`, later ones are `pending`. A variable of a later step is never read.
  defp view(%InstanceProjection{} = p) do
    current = List.first(p.current_nodes)
    at = Enum.find_index(@steps, &(&1 == current)) || length(@steps)

    steps =
      for {step, i} <- Enum.with_index(@steps) do
        cond do
          i < at ->
            %{
              "step" => step,
              "state" => Map.get(p.variables, step <> "_state", "done"),
              "reason" => Map.get(p.variables, step <> "_reason")
            }

          i == at and p.status == :active ->
            %{"step" => step, "state" => "open", "reason" => nil}

          true ->
            %{"step" => step, "state" => "pending", "reason" => nil}
        end
      end

    %{
      "id" => p.instance_id,
      "state" => state(p.status),
      "steps" => steps,
      "next_step" => if(p.status == :active, do: current),
      "employee_id" => Map.get(p.variables, "employee_id"),
      "started_by" => p.started_by,
      "started_at" => DateTime.to_iso8601(p.started_at)
    }
  end

  defp state(:active), do: "open"
  defp state(:completed), do: "closed"
  defp state(:cancelled), do: "cancelled"
  defp state(:error), do: "error"

  # --- lazy activation -------------------------------------------------------------------------

  defp ensure_active(prefix) do
    case Definitions.get_active_by_name(@definition, prefix: prefix) do
      {:ok, row} -> if hr_stamped?(row), do: :ok, else: {:error, :definition_not_active}
      {:error, :not_found} -> activate_draft(prefix)
      _ -> {:error, :definition_not_active}
    end
  end

  defp activate_draft(prefix) do
    rows =
      from(d in ProcessDefinition,
        where: d.name == ^@definition,
        order_by: [desc: d.created_at, desc: d.id]
      )
      |> Repo.all(prefix: prefix)

    with [%{status: :draft} = draft | _] <- rows,
         true <- Enum.all?(rows, &hr_stamped?/1),
         true <- OwnerStamp.graph_hash(draft.graph) == draft.owner_body_hash,
         {:ok, authority} <- ProcessActivator.system_authority(prefix),
         {:ok, _} <- Definitions.activate(draft.id, prefix: prefix, activator: authority) do
      :ok
    else
      refused ->
        # A concurrent first start may have activated it.
        case Definitions.get_active_by_name(@definition, prefix: prefix) do
          {:ok, _} ->
            :ok

          _ ->
            Logger.warning("hr hiring definition not activated: #{inspect(elem_or(refused))}")
            {:error, :definition_not_active}
        end
    end
  end

  defp elem_or({:error, reason}) when is_tuple(reason), do: elem(reason, 0)
  defp elem_or({:error, reason}), do: reason
  defp elem_or(_), do: :not_activatable

  defp hr_stamped?(row), do: match?({:ok, %{module_id: "hr"}}, OwnerStamp.from_row(row))
end

defmodule Letflow.Modules.Hr.OrderApproval do
  @moduledoc """
  T-4431 (H2 build task B7; design `docs/bp/hr/h2-order-engine.md` section 5.4): the approval mode
  `by process roles` of the HR orders.

  The mode is the module's own approval route (`Letflow.Approval.Routes`, the `hr` row): no stored
  route (or one with no stage) is the mode `one person`, a stored route is `by process roles`.
  `Letflow.Modules.Hr.Orders.approve/3` asks `mode/1` and, in this mode, calls `step/3`, so the one
  route `POST /orders/:id/approve` serves both modes:

    * a `draft` order is EXECUTED: the state becomes `executed` (history fact 1) and the instance of
      the process `hr_order_approval` of the HR pack starts, with the order id as its variable. The
      one task of the process is the approval stage of the route (`approval_route`, a `module_task`:
      only this module moves it);
    * an `executed` order takes the DECISION of the stage (`decision` `approve` or `reject`, default
      `approve`) through `Letflow.Engine.complete_task/3`, so the stage's own rules apply (the approver
      is the route's role holder or person, the starter does not decide unless the stage says
      `one_action`, a decision is given once, only a person who signed in decides). When the stage
      completes, `Orders.complete_approval/3` runs the rest of the one-person approval (register row,
      `approved`, the kind's posting). A rejection cancels the instance and the order goes back to
      `draft`.

  The decision is the engine's transaction and cannot be nested in another one, so the posting is a
  second transaction: when it was refused (for example the year of the order date) the instance is
  already completed, the order stays `executed` and the same call again runs the posting.

  The instance of an order is looked up among the instances of the HR-stamped `hr_order_approval`
  definition only (T-5442); the process itself is module-only, so no route starts it with chosen
  variables.

  Refusals: `:not_found`, `:order_not_draft`/`:order_not_executed` (an order in any other state),
  `:order_date_outside_period` (checked before the decision), `:invalid_decision`, the stage's own
  `approval_route_*` refusals, and `:approval_not_pending` (the task of the instance is gone).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Approval.Route
  alias Letflow.Engine
  alias Letflow.Engine.Task
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Modules.Hr.HiringProcess
  alias Letflow.Modules.Hr.Orders
  alias Letflow.Repo

  @definition "hr_order_approval"
  @stage_node "approve"
  @module "hr"

  @doc "The process key of the approval process of the HR pack."
  @spec definition() :: String.t()
  def definition, do: @definition

  @doc "The id of the one task node of the process (the stage)."
  @spec stage_node() :: String.t()
  def stage_node, do: @stage_node

  @doc "`:process_roles` when the module has a stored route with a stage, else `:one_person`."
  @spec mode(String.t()) :: :one_person | :process_roles
  def mode(prefix) when is_binary(prefix) do
    case Repo.get_by(Route, [module_id: @module], prefix: prefix) do
      %Route{stages: [_ | _]} -> :process_roles
      _none -> :one_person
    end
  end

  @doc "One step of the mode by process roles: execute a draft, decide an executed order."
  @spec step(String.t(), term(), map()) :: {:ok, map()} | {:error, term()}
  def step(prefix, id, opts) do
    with {:ok, order} <- Orders.get(prefix, id) do
      case order["state"] do
        "draft" -> execute(prefix, id, opts)
        "executed" -> decide(prefix, id, order, opts)
        _other -> {:error, :order_not_draft}
      end
    end
  end

  # Draft -> executed and the instance, in one transaction: a refused start leaves the draft.
  defp execute(prefix, id, %{actor_id: actor}) do
    Orders.locked_transaction(prefix, id, fn ->
      with {:ok, order} <- Orders.get(prefix, id),
           :ok <- Orders.check_draft_state(order),
           :ok <- Orders.check_period_of(prefix, order),
           :ok <- HiringProcess.ensure_active(prefix, @definition),
           {:ok, _} <- Orders.set_state(prefix, order, %{"state" => "executed"}, actor),
           {:ok, _} <- start_instance(prefix, order, actor),
           {:ok, order} <- Orders.get(prefix, id) do
        order
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp start_instance(prefix, order, actor) do
    Engine.create(
      %{
        definition_name: @definition,
        initial_variables: %{"order_id" => order["record_id"]},
        actor_id: actor,
        idempotency_key: "hr-order-approval:" <> Ecto.UUID.generate()
      },
      prefix: prefix,
      module_start: true
    )
  end

  defp decide(prefix, id, order, %{actor_id: actor} = opts) do
    with {:ok, decision} <- decision(opts),
         {:ok, projection} <- instance_of(prefix, order) do
      case projection.status do
        # The stage completed earlier and the posting was refused: run it again.
        :completed -> Orders.complete_approval(prefix, id, actor)
        :active -> decide_task(prefix, id, order, projection, decision, opts)
        _cancelled -> {:error, :approval_not_pending}
      end
    end
  end

  defp decide_task(prefix, id, order, projection, decision, %{actor_id: actor} = opts) do
    with :ok <- Orders.check_period_of(prefix, order),
         %Task{id: task_id} <- pending_task(prefix, projection.instance_id),
         attrs = %{
           output_variables: %{"decision" => decision},
           actor_id: actor,
           idempotency_key: "hr-order-decision:" <> Ecto.UUID.generate()
         },
         {:ok, _} <-
           Engine.complete_task(task_id, attrs,
             prefix: prefix,
             credential: Map.get(opts, :credential)
           ) do
      settle(prefix, id, projection.instance_id, actor)
    else
      nil -> {:error, :approval_not_pending}
      {:error, _} = error -> error
    end
  end

  # What the decision did to the instance: completed (run the posting), cancelled (a rejection: the
  # order is a draft again) or still open (the stage waits for more approvals).
  defp settle(prefix, id, instance_id, actor) do
    status =
      Repo.one(
        from(p in InstanceProjection, where: p.instance_id == ^instance_id, select: p.status),
        prefix: prefix
      )

    case status do
      :completed -> Orders.complete_approval(prefix, id, actor)
      :cancelled -> reopen(prefix, id, actor)
      _open -> Orders.get(prefix, id)
    end
  end

  defp reopen(prefix, id, actor) do
    Orders.locked_transaction(prefix, id, fn ->
      with {:ok, order} <- Orders.get(prefix, id),
           {:ok, _} <- Orders.set_state(prefix, order, %{"state" => "draft"}, actor),
           {:ok, order} <- Orders.get(prefix, id) do
        order
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp decision(opts) do
    case Map.get(opts, :decision, "approve") do
      d when d in ["approve", "reject"] -> {:ok, d}
      _other -> {:error, :invalid_decision}
    end
  end

  # The newest instance of the process that carries this order; a rejected order may have had earlier ones.
  # Only an instance of the HR pack's own definition counts (T-5442): the start variables of any other
  # definition are the starter's choice, and a completed one would approve the order with no decision.
  defp instance_of(prefix, order) do
    id = order["record_id"]
    ids = HiringProcess.definition_ids(prefix, @definition)

    q =
      from(p in InstanceProjection,
        where: p.definition_id in ^ids and fragment("?->>'order_id' = ?", p.variables, ^id),
        order_by: [desc: p.started_at],
        limit: 1
      )

    case Repo.one(q, prefix: prefix) do
      nil -> {:error, :approval_not_pending}
      projection -> {:ok, projection}
    end
  end

  defp pending_task(prefix, instance_id) do
    Repo.one(
      from(t in Task,
        where:
          t.instance_id == ^instance_id and t.node_id == ^@stage_node and t.status == :pending,
        limit: 1
      ),
      prefix: prefix
    )
  end
end

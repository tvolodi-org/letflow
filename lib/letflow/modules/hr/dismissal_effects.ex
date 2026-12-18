defmodule Letflow.Modules.Hr.DismissalEffects do
  @moduledoc """
  T-4452 (HR slice H4, build task H4-2; design `docs/bp/hr/h4-dismissal.md` section 1): what the
  approval of a `dismissal` order does, and what its cancelling order undoes. Called by
  `Letflow.Modules.Hr.OrderKinds` inside the approve transaction of `Letflow.Modules.Hr.Orders`,
  so all writes and the order number commit or roll back together.

  `post/2` checks the refusal rules R1 to R6 again (the card, the probation or the basis may have
  changed since the draft), closes the open assignment rows with the last working day and the
  order, sets the card `dismissed` (which makes it read-only, `Letflow.Modules.Hr.Cards`) and
  retires the org employee (D4). A card entered without a hiring has no assignment row.

  `reverse/2` reopens the rows this order closed, sets the card `working` and the org employee
  active. A card that is no longer `dismissed` refuses with `:order_not_cancellable`.

  H5-5: the approval writes the `compensation` movement of the leave balance (the days the order
  carries, typed by the officer or proposed from the balance at the order date,
  `Letflow.Modules.Hr.LeaveMovements.record_compensation/3`); the reversal writes the same days
  back as a `returned` movement.

  The date of the dismissal is not a card field: `date/2` reads it from the order that stands.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Dismissal
  alias Letflow.Modules.Hr.LeaveMovements
  alias Letflow.Modules.Org
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @card "hr_employee_card"
  @assignment "hr_assignment"
  @closing ~w(to_date closing_order_id)

  @doc "The posting of an approved dismissal order."
  @spec post(map(), map()) :: :ok | {:error, term()}
  def post(%{"employees" => [emp], "body" => body} = order, %{prefix: prefix, actor_id: actor}) do
    order_id = order["record_id"]
    closing = %{"to_date" => body["last_working_day"], "closing_order_id" => order_id}
    typed = %{order | "body" => Dismissal.typed_body(body)}

    with {:ok, _} <- Dismissal.expand(prefix, typed, order_id),
         {:ok, card} <- ReadApi.lookup(prefix, emp, [@card]),
         :ok <- rewrite_rows(prefix, open_rows(prefix, emp), &Map.merge(&1, closing), actor),
         :ok <- set_status(prefix, card, "dismissed", actor),
         {:ok, _} <- Org.retire_employee(prefix, card["org_employee_id"], org_opts(actor)),
         :ok <- LeaveMovements.record_compensation(prefix, order, %{actor_id: actor}) do
      :ok
    end
  end

  def post(_order, _ctx), do: {:error, :employees_invalid}

  @doc "The reversal, run when the cancelling order of a dismissal order is approved."
  @spec reverse(map(), map()) :: :ok | {:error, term()}
  def reverse(%{"employees" => [emp], "record_id" => order_id} = order, %{
        prefix: prefix,
        actor_id: actor
      }) do
    with {:ok, %{"status" => "dismissed"} = card} <- ReadApi.lookup(prefix, emp, [@card]),
         :ok <-
           rewrite_rows(prefix, closed_rows(prefix, order_id), &Map.drop(&1, @closing), actor),
         :ok <- set_status(prefix, card, "working", actor),
         {:ok, _} <- Org.reactivate_employee(prefix, card["org_employee_id"], org_opts(actor)),
         :ok <- LeaveMovements.record_compensation_returned(prefix, order, %{actor_id: actor}) do
      :ok
    else
      _ -> {:error, :order_not_cancellable}
    end
  end

  def reverse(_order, _ctx), do: {:error, :order_not_cancellable}

  @doc """
  The last working day of the dismissal order that dismissed the card, or `nil`: the newest order
  of kind `dismissal` for the card that is approved, printed or closed.
  """
  @spec date(String.t(), String.t()) :: String.t() | nil
  def date(prefix, emp) do
    as_employee = [emp]

    q =
      from(r in Latest,
        where:
          r.entity_type == "hr_order" and not r.deleted and
            fragment("?->>'kind' = 'dismissal'", r.field_values) and
            fragment("?->>'state' in ('approved', 'printed', 'closed')", r.field_values) and
            fragment("?->'employees' @> ?::jsonb", r.field_values, ^as_employee),
        order_by: [desc: r.inserted_at],
        limit: 1,
        select: fragment("?->'body'->>'last_working_day'", r.field_values)
      )

    Repo.one(q, prefix: prefix)
  end

  defp open_rows(prefix, emp) do
    from(r in Latest,
      where:
        r.entity_type == @assignment and not r.deleted and
          fragment("?->>'employee_id' = ?", r.field_values, ^emp) and
          fragment("?->>'to_date' is null", r.field_values),
      lock: "FOR UPDATE"
    )
    |> Repo.all(prefix: prefix)
  end

  defp closed_rows(prefix, order_id) do
    from(r in Latest,
      where:
        r.entity_type == @assignment and not r.deleted and
          fragment("?->>'closing_order_id' = ?", r.field_values, ^order_id),
      lock: "FOR UPDATE"
    )
    |> Repo.all(prefix: prefix)
  end

  defp rewrite_rows(prefix, rows, change, actor) do
    Enum.reduce_while(rows, :ok, fn row, :ok ->
      case update(prefix, @assignment, row.record_id, change.(row.field_values), actor) do
        {:ok, _} -> {:cont, :ok}
        {:error, _} = err -> {:halt, err}
      end
    end)
  end

  defp set_status(prefix, card, status, actor) do
    values = card |> Map.drop(["record_id", "entity_type"]) |> Map.put("status", status)
    with {:ok, _} <- update(prefix, @card, card["record_id"], values, actor), do: :ok
  end

  defp update(prefix, type, id, values, actor) do
    attrs = %{
      entity_type: type,
      record_id: id,
      field_values: values,
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    Records.update_record(attrs, prefix, ManagedTypes.owner_for!(Hr))
  end

  defp org_opts(actor),
    do: %{actor_id: actor, idempotency_key: "hr-dismissal-employee:" <> Ecto.UUID.generate()}
end

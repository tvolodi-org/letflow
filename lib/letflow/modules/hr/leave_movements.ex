defmodule Letflow.Modules.Hr.LeaveMovements do
  @moduledoc """
  T-4458 (HR slice H5, build task H5-3; design `docs/bp/hr/h5-vacation.md` sections 3 and 8, row
  H5-3): the register of the leave balance.

  One row per movement of the balance of one employee (`hr_leave_movement`): `taken` (the approved
  annual-leave order, the counted days with a minus sign), `returned` (its cancelling order, the
  same days with a plus sign), `compensation` (the dismissal order, H5-5) and `correction` (the
  officer's word, with a reason, either sign). The register is not a ledger (D-225): it only
  grows, a movement is never deleted and a returned leave keeps its `taken` row.

  The STORED balance is the sum of the movements of the card. The earned days (the computed
  accrual of the service) are not part of it: they are computed on the fly and the balance read
  that adds them is the task T-4593. The leave application and order forms show the earned days
  plus this sum (`Letflow.Modules.Hr.Leave`).

  The register starts empty with this version: a leave order approved before it (module version
  below 0.9.0) has no `taken` row and is not counted, because the module has no upgrade hook that
  could write one. The officer records that opening balance with a correction, which is the way
  the design names it (design section 3: the first correction is the opening balance).

  The correction (R7) writes one `correction` row: a reason is required, the days value is
  neither zero nor more than two decimals. The tenant is the `prefix` only (INV-1); no route
  takes a tenant identifier. No masking, encryption, reveal action or read log (D-277).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Modules.Hr
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @type_name "hr_leave_movement"
  @card "hr_employee_card"
  @order "hr_order"
  @reason_max 500
  @reason_bytes_max 2_000
  # The strict decimal of the entity type holds two decimals and three integer digits.
  @days_max "999.99"

  @doc """
  The stored balance of a card and its movements, newest date first. An id that is not a card of
  this tenant (unknown, malformed, another tenant's) is `{:error, :not_found}` (INV-5, INV-10).
  """
  @spec read(String.t(), term()) :: {:ok, map()} | {:error, :not_found}
  def read(prefix, card_id) when is_binary(prefix) do
    with {:ok, card} <- card(prefix, card_id) do
      rows = rows(prefix, card)

      {:ok,
       %{
         "employee_card_id" => card,
         "balance" => Decimal.to_string(sum(rows), :normal),
         "movements" => Enum.map(rows, &view/1)
       }}
    end
  end

  @doc "The stored balance of a card: the sum of its movements (zero when it has none)."
  @spec stored_balance(String.t(), term()) :: Decimal.t()
  def stored_balance(prefix, card_id) when is_binary(prefix) do
    prefix |> rows(card_id) |> sum()
  end

  @doc """
  A correction of the balance (R7): one `correction` row with a reason and a signed number of
  days. The days value is neither zero nor more than two decimals. Refusals write nothing:
  `reason_required`, `reason_too_long`, `days_invalid`, `{:field_not_allowed, key}`.
  """
  @spec correct(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def correct(prefix, card_id, attrs, %{actor_id: actor})
      when is_binary(prefix) and is_map(attrs) do
    with :ok <- check_keys(attrs, ~w(days reason)),
         {:ok, card} <- card(prefix, card_id),
         {:ok, reason} <- reason(Map.get(attrs, "reason")),
         {:ok, days} <- days(Map.get(attrs, "days")) do
      fv = %{
        "employee_card_id" => card,
        "date" => Date.to_iso8601(Date.utc_today()),
        "kind" => "correction",
        "days" => days,
        "source" => "correction",
        "reason" => reason
      }

      with {:ok, row} <- write(prefix, fv, actor, "hr-leave:correction:" <> Ecto.UUID.generate()),
           do: {:ok, view(row)}
    end
  end

  @doc """
  The `taken` movement of an approved annual-leave order: the counted days with a minus sign, on
  the day of the order. A leave without pay and a study leave do not change the balance, so they
  write nothing.
  """
  @spec record_taken(String.t(), map(), map()) :: :ok | {:error, term()}
  def record_taken(prefix, order, %{days: days, actor_id: actor}) when is_binary(prefix) do
    case order do
      %{
        "body" => %{"leave_type" => "annual_leave"},
        "employees" => [emp],
        "order_date" => date,
        "record_id" => id
      } ->
        fv = %{
          "employee_card_id" => emp,
          "date" => date,
          "kind" => "taken",
          "days" => days_string(-days),
          "source" => "order",
          "source_id" => id
        }

        with {:ok, _row} <- write(prefix, fv, actor, "hr-leave:take:" <> id), do: :ok

      _ ->
        :ok
    end
  end

  @doc """
  The `returned` movement of a cancelled leave order: the days of its `taken` movement with a
  plus sign, on the day of the cancelling order. A leave order that never wrote a `taken` row (a
  leave without pay, an order approved before the register) writes nothing: the register only
  grows and the days of that order never left the balance.
  """
  @spec record_returned(String.t(), map(), map()) :: :ok | {:error, term()}
  def record_returned(prefix, order, %{actor_id: actor}) when is_binary(prefix) do
    with %{"record_id" => id, "employees" => [emp]} = order,
         %Latest{} = taken <- taken_of(prefix, id),
         %{"days" => days} = taken.field_values,
         %Latest{} = cancelling <- cancelling_order(prefix, id) do
      fv = %{
        "employee_card_id" => emp,
        "date" => cancelling.field_values["order_date"],
        "kind" => "returned",
        "days" => days_string(Decimal.abs(decimal(days))),
        "source" => "order",
        "source_id" => cancelling.record_id
      }

      with {:ok, _row} <- write(prefix, fv, actor, "hr-leave:return:" <> id), do: :ok
    else
      _ -> :ok
    end
  end

  # --- the register ----------------------------------------------------------------------------

  defp rows(prefix, card_id) when is_binary(card_id) do
    Repo.all(
      from(r in Latest,
        where:
          r.entity_type == ^@type_name and not r.deleted and
            fragment("?->>'employee_card_id' = ?", r.field_values, ^card_id),
        order_by: [desc: fragment("?->>'date'", r.field_values), asc: r.record_id]
      ),
      prefix: prefix
    )
  end

  defp rows(_prefix, _card_id), do: []

  defp sum(rows) do
    rows
    |> Enum.reduce(Decimal.new(0), fn row, acc ->
      Decimal.add(acc, decimal(row.field_values["days"]))
    end)
    |> Decimal.round(2)
  end

  defp view(row) do
    row.field_values
    |> Map.take(~w(date kind days source source_id reason))
    |> Map.put("id", row.record_id)
  end

  # The `taken` row of a leave order (the register keeps it when the leave is returned).
  defp taken_of(prefix, order_id) do
    Repo.one(
      from(r in Latest,
        where:
          r.entity_type == ^@type_name and not r.deleted and
            fragment("?->>'kind' = 'taken'", r.field_values) and
            fragment("?->>'source_id' = ?", r.field_values, ^order_id),
        limit: 1
      ),
      prefix: prefix
    )
  end

  # The cancelling order of a leave order: the one order that cites it (a second one is refused).
  defp cancelling_order(prefix, leave_order_id) do
    Repo.one(
      from(r in Latest,
        where:
          r.entity_type == ^@order and not r.deleted and
            fragment("?->>'cancels_order_id' = ?", r.field_values, ^leave_order_id),
        limit: 1
      ),
      prefix: prefix
    )
  end

  defp card(prefix, id) do
    case ReadApi.lookup(prefix, id, [@card]) do
      {:ok, %{"record_id" => card}} -> {:ok, card}
      _ -> {:error, :not_found}
    end
  end

  # --- the values ------------------------------------------------------------------------------

  # SF-01: the byte bound comes before any per-character work.
  defp reason(v) when is_binary(v) and byte_size(v) <= @reason_bytes_max do
    text = String.trim(v)

    cond do
      text == "" -> {:error, :reason_required}
      String.length(text) > @reason_max -> {:error, :reason_too_long}
      true -> {:ok, text}
    end
  end

  defp reason(v) when is_binary(v), do: {:error, :reason_too_long}
  defp reason(_v), do: {:error, :reason_required}

  # R7: a signed number of days, never zero, at most two decimals and inside the strict decimal
  # of the entity type.
  defp days(v) when is_integer(v), do: days(Integer.to_string(v))
  defp days(v) when is_float(v), do: days(Float.to_string(v))

  defp days(v) when is_binary(v) and byte_size(v) <= 8 do
    # A NaN and the infinities are not days. A NaN has no order and `Decimal.compare/2` raises
    # on it, so the parse is bound to a FINITE coefficient here: a body that carries one is
    # refused with the typed error, never a 500 (INV-8; the same idiom as the decimal cursor,
    # lib/letflow/entities/query/cursor.ex).
    with {%Decimal{coef: coef} = d, ""} when is_integer(coef) <- Decimal.parse(v),
         true <- Decimal.compare(d, 0) != :eq,
         true <- Decimal.scale(d) <= 2,
         true <- Decimal.compare(Decimal.abs(d), Decimal.new(@days_max)) != :gt do
      {:ok, days_string(d)}
    else
      _ -> {:error, :days_invalid}
    end
  end

  defp days(_v), do: {:error, :days_invalid}

  defp days_string(days) when is_integer(days), do: days_string(Decimal.new(days))

  defp days_string(days) when is_float(days), do: days_string(Decimal.from_float(days))

  defp days_string(%Decimal{} = days),
    do: days |> Decimal.round(2) |> Decimal.to_string(:normal)

  defp decimal(v) when is_binary(v) do
    case Decimal.parse(v) do
      {d, ""} -> d
      _ -> Decimal.new(0)
    end
  end

  defp decimal(v) when is_integer(v), do: Decimal.new(v)
  defp decimal(_v), do: Decimal.new(0)

  defp check_keys(map, allowed) do
    case Enum.find(Map.keys(map), &(&1 not in allowed)) do
      nil -> :ok
      key -> {:error, {:field_not_allowed, to_string(key)}}
    end
  end

  # --- the write -------------------------------------------------------------------------------

  defp write(prefix, fv, actor, idem) do
    attrs = %{
      entity_type: @type_name,
      field_values: fv,
      actor_id: actor,
      idempotency_key: idem
    }

    # scope-all: SEC-518-R1 (hr module, tenant-wide type; own-record system path)
    case Records.create_record(attrs, prefix, ManagedTypes.owner_for!(Hr)) do
      {:ok, %{record: r}} -> {:ok, r}
      {:error, _} = err -> err
    end
  end
end

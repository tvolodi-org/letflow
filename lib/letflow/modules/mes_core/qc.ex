defmodule Letflow.Modules.MesCore.Qc do
  @moduledoc """
  Write path of the QC sample and result entities of `mes_core` (MES M6).

  Practice followed: ISO 9001 clause 8.6 (release of products only after the planned checks are satisfied,
  the releasing person is recorded) and 8.7 (nonconforming outputs are held or rejected), with the limits
  of a result line as in a certificate of analysis. Customisation points: parameter names, units and limits
  are free text and numbers of the call (a tenant's process or screen offers its own specification list),
  and who may draw, record or decide is the permission of the route that later calls these functions.

  * `draw_sample/4`: a sample of a batch record whose work order is `in_progress` or `completed`;
    `sample_no` from 1 per batch record, status `open`.
  * `add_result/4`: a result line on an `open` sample: `parameter`, `value`, optional `limit_min`,
    `limit_max` (decimal text, min not above max) and `unit`. `in_limits` is computed here.
  * `decide/5`: `release`, `hold` or `reject` of an `open` or `held` sample, with the deciding user and an
    optional note. `release` needs at least one result line and all lines in limits (otherwise
    `:results_out_of_limits`); `hold` and `reject` need a note. `released` and `rejected` are final.

  Same transaction, audit and `opts` as `Letflow.Modules.MesCore.WorkOrders`. No route and no permission yet.
  """

  alias Letflow.Modules.MesCore.Recipes
  alias Letflow.Modules.ReadApi

  @order "mes_work_order"
  @batch "mes_batch_record"
  @sample "mes_qc_sample"
  @result "mes_qc_result"
  @decisions %{"release" => "released", "hold" => "held", "reject" => "rejected"}

  @spec draw_sample(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def draw_sample(prefix, batch_id, attrs, opts) when is_binary(prefix) and is_map(attrs) do
    Recipes.run(prefix, opts, "draw_sample/4", fn actor, idem ->
      with {:ok, bid} <- Recipes.fetch(prefix, batch_id, @batch, :batch_not_found),
           {:ok, %{"work_order_id" => oid}} <- get(prefix, bid, @batch),
           {:ok, %{"status" => st}} <- get(prefix, oid, @order),
           true <- st in ["in_progress", "completed"] || {:error, :order_not_sampleable} do
        fv = %{
          "batch_record_id" => bid,
          "sample_no" => Recipes.max_of(prefix, @sample, "batch_record_id", bid, "sample_no") + 1,
          "status" => "open",
          "drawn_by" => actor,
          "drawn_at" => DateTime.to_iso8601(DateTime.utc_now())
        }

        Recipes.write(prefix, :create, @sample, nil, fv, actor, idem, "mes_qc_sample.drawn")
      end
    end)
  end

  @spec add_result(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def add_result(prefix, sample_id, attrs, opts) when is_binary(prefix) and is_map(attrs) do
    Recipes.run(prefix, opts, "add_result/4", fn actor, idem ->
      with {:ok, sid} <- Recipes.fetch(prefix, sample_id, @sample, :sample_not_found),
           {:ok, %{"status" => "open"}} <- get(prefix, sid, @sample),
           {:ok, param} <- text(attrs["parameter"], 100, :parameter_invalid),
           {:ok, unit} <- optional_text(attrs["unit"], 20, :unit_invalid),
           {:ok, value} <- num(attrs["value"], :value_invalid),
           {:ok, lo} <- optional_num(attrs["limit_min"], :limit_invalid),
           {:ok, hi} <- optional_num(attrs["limit_max"], :limit_invalid),
           :ok <- ordered(lo, hi) do
        in_limits =
          (is_nil(lo) or Decimal.compare(value.d, lo.d) != :lt) and
            (is_nil(hi) or Decimal.compare(value.d, hi.d) != :gt)

        fv =
          %{
            "sample_id" => sid,
            "line_no" => Recipes.max_of(prefix, @result, "sample_id", sid, "line_no") + 1,
            "parameter" => param,
            "value" => value.s,
            "in_limits" => in_limits,
            "recorded_by" => actor,
            "recorded_at" => DateTime.to_iso8601(DateTime.utc_now())
          }
          |> put("limit_min", lo && lo.s)
          |> put("limit_max", hi && hi.s)
          |> put("unit", unit)

        Recipes.write(prefix, :create, @result, nil, fv, actor, idem, "mes_qc_result.recorded")
      else
        {:ok, %{}} -> {:error, :sample_decided}
        other -> other
      end
    end)
  end

  @spec decide(String.t(), term(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def decide(prefix, sample_id, decision, attrs, opts) when is_binary(prefix) and is_map(attrs) do
    Recipes.run(prefix, opts, "decide/5", fn actor, idem ->
      with {:ok, to} <- target(decision),
           {:ok, sid} <- Recipes.fetch(prefix, sample_id, @sample, :sample_not_found),
           {:ok, %{"status" => st} = fv} <- get(prefix, sid, @sample),
           true <- st in ["open", "held"] || {:error, :sample_decided},
           {:ok, note} <- note(to, attrs["note"]),
           :ok <- release_ok(prefix, to, sid) do
        new =
          fv
          |> Map.merge(%{
            "status" => to,
            "decided_by" => actor,
            "decided_at" => DateTime.to_iso8601(DateTime.utc_now())
          })
          |> put("decision_note", note)

        Recipes.write(
          prefix,
          :update,
          @sample,
          sid,
          new,
          actor,
          idem,
          "mes_qc_sample.#{decision}"
        )
      end
    end)
  end

  defp target(d) when is_binary(d) and is_map_key(@decisions, d), do: {:ok, @decisions[d]}
  defp target(_), do: {:error, :decision_invalid}

  defp note("released", n), do: optional_text(n, 500, :note_invalid)
  defp note(_, n), do: text(n, 500, :note_invalid)

  defp release_ok(_prefix, to, _sid) when to != "released", do: :ok

  defp release_ok(prefix, _to, sid) do
    case Recipes.rows(prefix, @result, "sample_id", sid) do
      [] ->
        {:error, :no_results}

      rows ->
        if Enum.all?(rows, fn {_, fv} -> fv["in_limits"] == true end),
          do: :ok,
          else: {:error, :results_out_of_limits}
    end
  end

  defp get(prefix, id, type) do
    case ReadApi.lookup(prefix, id, [type]) do
      {:ok, m} -> {:ok, Map.drop(m, ["record_id", "entity_type"])}
      _ -> {:error, :not_found}
    end
  end

  defp put(m, _k, nil), do: m
  defp put(m, k, v), do: Map.put(m, k, v)

  defp ordered(%{d: lo}, %{d: hi}),
    do: if(Decimal.compare(lo, hi) == :gt, do: {:error, :limit_invalid}, else: :ok)

  defp ordered(_, _), do: :ok

  # Decimal text bounded in bytes before parsing (SF-01); at most 6 decimals, magnitude below 1e12.
  defp num(v, reason) when is_binary(v) and byte_size(v) <= 20 do
    case Decimal.parse(v) do
      {d, ""} ->
        if not (Decimal.inf?(d) or Decimal.nan?(d)) and d.exp >= -6 and
             Decimal.lt?(Decimal.abs(d), 1_000_000_000_000),
           do: {:ok, %{d: d, s: Decimal.to_string(d, :normal)}},
           else: {:error, reason}

      _ ->
        {:error, reason}
    end
  end

  defp num(_, reason), do: {:error, reason}

  defp optional_num(nil, _), do: {:ok, nil}
  defp optional_num(v, reason), do: num(v, reason)

  defp optional_text(nil, _, _), do: {:ok, nil}
  defp optional_text(v, max, reason), do: text(v, max, reason)

  # Byte bound first (SF-01), then validity and blank checks.
  defp text(v, max, reason) when is_binary(v) and byte_size(v) <= max do
    if String.valid?(v) and String.trim(v) != "",
      do: {:ok, String.trim(v)},
      else: {:error, reason}
  end

  defp text(_, _, reason), do: {:error, reason}
end

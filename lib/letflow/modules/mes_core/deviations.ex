defmodule Letflow.Modules.MesCore.Deviations do
  @moduledoc """
  Write path of the deviation and signature entities of `mes_core` (MES M9).

  Practice followed: ISO 9001 clause 8.7 (nonconforming outputs are identified and recorded), ISA-88 batch
  exceptions, and for the signature 21 CFR Part 11.50 / EU GMP Annex 11 (a signature carries the signer, the
  time and its meaning), ICH Q7 and 21 CFR Part 11.70 (the signature is linked to the record it signs).
  The meaning of a signature is a closed set of four keys (`meanings/0`: prepared, verified, approved,
  released), each with one en, ru and kk text owned by this module; the stored value is the key. Deviation
  classes stay the tenant's own, and who may raise or sign is the permission of the route that later calls
  these functions.

  * `raise_deviation/4`: a deviation on a work order that is `in_progress`; `deviation_no` from 1 per order,
    `category` (process, material, equipment, other), `description` text. Status `open`.
  * `sign/4`: a signature on an open deviation: `meaning` exactly one of the four keys and the signer, which is the
    acting user. One signature per signer; signatures are never updated. The raiser may sign `prepared`
    only: `verified`, `approved` and `released` by `raised_by` are refused (T-5447; MES design
    `docs/design/mes/01-domain-and-fit-gap.md`, "GMP-like": release needs a second person; four-eyes).
  * `close_deviation/3`: `open -> closed`, only with an `approved` signature by a person other than the
    raiser.

  Same transaction, audit and `opts` as `Letflow.Modules.MesCore.WorkOrders`. Routes: `POST /work-orders/:id/deviations`, `POST /deviations/:id/signatures`, `POST /deviations/:id/close` of `Letflow.Modules.MesCore.Router`.
  """

  alias Letflow.Modules.MesCore.Recipes
  alias Letflow.Modules.ReadApi

  @order "mes_work_order"
  @dev "mes_deviation"
  @sig "mes_signature"
  @categories ["process", "material", "equipment", "other"]

  # One text per language for each meaning; the sentence a signature manifestation shows next to the name
  # and the time. The kk texts are a machine draft, to be confirmed by a Kazakh speaker.
  @meanings %{
    "prepared" => %{
      "en" => "Prepared this record",
      "ru" => "Подготовил(а) эту запись",
      "kk" => "Бұл жазбаны дайындады"
    },
    "verified" => %{
      "en" => "Verified this record",
      "ru" => "Проверил(а) эту запись",
      "kk" => "Бұл жазбаны тексерді"
    },
    "approved" => %{
      "en" => "Approved this record",
      "ru" => "Утвердил(а) эту запись",
      "kk" => "Бұл жазбаны бекітті"
    },
    "released" => %{
      "en" => "Released on the basis of this record",
      "ru" => "Выпустил(а) на основании этой записи",
      "kk" => "Осы жазба негізінде шығарды"
    }
  }

  @doc "The closed set of signature meanings: key => %{\"en\", \"ru\", \"kk\"} text."
  @spec meanings() :: %{String.t() => %{String.t() => String.t()}}
  def meanings, do: @meanings

  @spec raise_deviation(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def raise_deviation(prefix, order_id, attrs, opts) when is_binary(prefix) and is_map(attrs) do
    Recipes.run(prefix, opts, "raise_deviation/4", fn actor, idem ->
      with {:ok, oid} <- Recipes.fetch(prefix, order_id, @order, :order_not_found),
           {:ok, %{"status" => "in_progress"}} <- get(prefix, oid),
           {:ok, cat} <- category(attrs["category"]),
           {:ok, desc} <- text(attrs["description"], 2000, :description_invalid) do
        fv = %{
          "work_order_id" => oid,
          "deviation_no" =>
            Recipes.max_of(prefix, @dev, "work_order_id", oid, "deviation_no") + 1,
          "category" => cat,
          "description" => desc,
          "status" => "open",
          "raised_by" => actor,
          "raised_at" => DateTime.to_iso8601(DateTime.utc_now())
        }

        Recipes.write(prefix, :create, @dev, nil, fv, actor, idem, "mes_deviation.raised")
      else
        {:ok, %{}} -> {:error, :order_not_in_progress}
        other -> other
      end
    end)
  end

  @spec sign(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def sign(prefix, deviation_id, attrs, opts) when is_binary(prefix) and is_map(attrs) do
    Recipes.run(prefix, opts, "sign/4", fn actor, idem ->
      with {:ok, did} <- Recipes.fetch(prefix, deviation_id, @dev, :deviation_not_found),
           {:ok, %{"status" => "open"} = dev} <- get(prefix, did),
           {:ok, meaning} <- meaning(attrs["meaning"]),
           :ok <- second_person(dev, meaning, actor),
           :ok <- not_signed(prefix, did, actor) do
        fv = %{
          "deviation_id" => did,
          "signer_id" => actor,
          "meaning" => meaning,
          "signed_at" => DateTime.to_iso8601(DateTime.utc_now())
        }

        Recipes.write(prefix, :create, @sig, nil, fv, actor, idem, "mes_signature.signed")
      else
        {:ok, %{}} -> {:error, :deviation_closed}
        other -> other
      end
    end)
  end

  @spec close_deviation(String.t(), term(), map()) :: {:ok, map()} | {:error, term()}
  def close_deviation(prefix, deviation_id, opts) when is_binary(prefix) do
    Recipes.run(prefix, opts, "close_deviation/3", fn actor, idem ->
      with {:ok, did} <- Recipes.fetch(prefix, deviation_id, @dev, :deviation_not_found),
           {:ok, %{"status" => "open"} = fv} <- get(prefix, did),
           :ok <- approved_by_another(prefix, did, fv["raised_by"]) do
        Recipes.write(
          prefix,
          :update,
          @dev,
          did,
          Map.put(fv, "status", "closed"),
          actor,
          idem,
          "mes_deviation.closed"
        )
      else
        {:ok, %{}} -> {:error, :deviation_closed}
        other -> other
      end
    end)
  end

  defp get(prefix, id) do
    case ReadApi.lookup(prefix, id, [@order, @dev]) do
      {:ok, m} -> {:ok, Map.drop(m, ["record_id", "entity_type"])}
      _ -> {:error, :not_found}
    end
  end

  defp second_person(%{"raised_by" => actor}, meaning, actor) when meaning != "prepared",
    do: {:error, :raiser_cannot_approve}

  defp second_person(_dev, _meaning, _actor), do: :ok

  defp approved_by_another(prefix, did, raiser) do
    signatures = for {_, fv} <- Recipes.rows(prefix, @sig, "deviation_id", did), do: fv

    cond do
      signatures == [] ->
        {:error, :not_signed}

      Enum.any?(signatures, &(&1["meaning"] == "approved" and &1["signer_id"] != raiser)) ->
        :ok

      true ->
        {:error, :not_approved}
    end
  end

  defp not_signed(prefix, did, actor) do
    if Enum.any?(Recipes.rows(prefix, @sig, "deviation_id", did), fn {_, fv} ->
         fv["signer_id"] == actor
       end),
       do: {:error, :already_signed},
       else: :ok
  end

  defp meaning(m) when is_binary(m) and is_map_key(@meanings, m), do: {:ok, m}
  defp meaning(_), do: {:error, :meaning_invalid}

  defp category(c) when c in @categories, do: {:ok, c}
  defp category(_), do: {:error, :category_invalid}

  # Byte bound first (SF-01), then validity and blank checks.
  defp text(v, max, reason) when is_binary(v) and byte_size(v) <= max do
    if String.valid?(v) and String.trim(v) != "",
      do: {:ok, String.trim(v)},
      else: {:error, reason}
  end

  defp text(_, _, reason), do: {:error, reason}
end

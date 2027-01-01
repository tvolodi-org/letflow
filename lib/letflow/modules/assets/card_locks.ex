defmodule Letflow.Modules.Assets.CardLocks do
  @moduledoc """
  T-1490 / G3 (`docs/uat/ba-decisions/T-1486.md`, `docs/assets/asset-register.md` section 3): after the
  first posted document that names an asset card, its `inventory_number` and `kind` are read-only.

  A card "has a posting" when a document that names it carries a `posted` mark, whether or not the
  document was reversed later (a reversal leaves entries in the ledger, REQ-752). A draft or an
  issued-only document does not lock. The documents that name a card are the lines of every kind of
  `Kinds.all/0`: key `asset_id`, and for a change of kind the stored `asset_card_id`. The opening
  document does not post yet, so it locks nothing until it does.

  `check/4` runs inside `Cards.update_card/4`, under the per-card advisory lock, before anything is
  written. Residual race: posting handlers do not take that lock, so one PATCH that passes the check
  just before a posting commits can slip through; not closed here.

  The register lock (`check_register/2`, REQ-752 criterion 5) is the second lock of a card: a card
  whose balance rows on ledger `assets` sum above zero is still in the register, and
  `POST /cards/:id/retire` is refused until the asset is written off or reversed (the sum is zero
  again). It is read through the caller's own ledger read authorization, so the caller that may not
  read the register never gets here (the route answers the 404 of the read routes). The sum itself
  is `register_balance/2` (every row of every page of the read), the value `check_register/2`
  decides on.

  Isolation by `prefix` alone on every query (INV-1); every value is bound (INV-7). The register
  read takes its prefix from the authorized value of the caller, never from a caller argument.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.Record.Latest
  alias Letflow.Ledger
  alias Letflow.Modules.Assets.Documents.Kinds
  alias Letflow.Modules.Assets.Documents.Posting
  alias Letflow.Repo

  # The page of the register read (the core caps its own page at 200 rows).
  @balance_page 200

  @doc """
  `:ok` when neither `inventory_number` nor `kind` differs between `stored_fv` (the card before the
  change) and `merged_fv` (after the caller's body is merged in), or when the card has no posted
  document; else the first locked field, inventory number first.
  """
  @spec check(String.t(), term(), map(), map()) ::
          :ok | {:error, :inventory_number_locked | :kind_locked}
  def check(prefix, card_id, stored_fv, merged_fv)
      when is_binary(prefix) and is_map(stored_fv) and is_map(merged_fv) do
    changed =
      Enum.find(
        [{"inventory_number", :inventory_number_locked}, {"kind", :kind_locked}],
        fn {key, _} -> Map.get(stored_fv, key) != Map.get(merged_fv, key) end
      )

    case changed do
      nil -> :ok
      {_key, reason} -> if posted?(prefix, card_id), do: {:error, reason}, else: :ok
    end
  end

  @doc "True when a document that names card `card_id` carries a `posted` mark."
  @spec posted?(String.t(), term()) :: boolean()
  def posted?(prefix, card_id) when is_binary(prefix) and is_binary(card_id) do
    doc_ids =
      Kinds.all()
      |> Enum.flat_map(fn spec -> document_ids(prefix, spec, card_id) end)
      |> Enum.uniq()

    marks = Posting.marks(prefix, doc_ids)
    Enum.any?(doc_ids, fn id -> Map.has_key?(Map.get(marks, id, %{}), "posted") end)
  end

  def posted?(_prefix, _card_id), do: false

  @doc """
  `:ok` when the card is not in the asset register, else `{:error, :asset_in_register}`.

  REQ-752 criterion 5: a card whose balance rows on ledger `assets` sum above zero is still in the
  register, so it may not be retired; the retire is accepted again when the asset is written off or
  reversed (the sum is zero).

  The balance is read through the caller's own ledger read authorization (`Letflow.Ledger.authorize/3`
  with the purpose `:read`, `Letflow.Ledger.balances/4` filtered on the slot `asset`, which holds the
  card's record id). Only a tenant-wide read proves it: a scoped read sees a filtered page (REQ-693)
  and an empty page proves nothing. A read that is not tenant-wide, a read that fails and a quantity
  that is not a number all fail closed: the card counts as in the register.

  The sum is over EVERY balance row of the card (a card may sit in more than one placement), so the
  pages of the read are followed to the end.
  """
  @spec check_register(term(), term()) :: :ok | {:error, :asset_in_register}
  def check_register(authorized, card_id) when is_binary(card_id) do
    case register_balance(authorized, card_id) do
      {:ok, sum} -> if Decimal.compare(sum, 0) == :gt, do: {:error, :asset_in_register}, else: :ok
      :error -> {:error, :asset_in_register}
    end
  end

  @doc """
  The balance of the card in the register: the sum of the quantity of EVERY balance row of the
  card, over every page of the read.

  `{:ok, sum}` when the balance could be read, `:error` when it could not: a read that is not
  tenant-wide, a read that fails and a quantity that is not a number all fail closed, so the card
  counts as in the register (`check_register/2`).
  """
  @spec register_balance(term(), term()) :: {:ok, Decimal.t()} | :error
  def register_balance(authorized, card_id) when is_binary(card_id) do
    if tenant_wide?(authorized) do
      sum_balances(authorized, card_id, nil, Decimal.new(0))
    else
      :error
    end
  end

  defp tenant_wide?(authorized), do: is_map(authorized) and Map.get(authorized, :scope) == :all

  defp sum_balances(authorized, card_id, cursor, sum) do
    page = %{limit: @balance_page, cursor: cursor}

    case Ledger.balances(authorized, {:posting_seq, :latest}, %{"asset" => card_id}, page) do
      {:ok, %{rows: rows, next_cursor: next}} ->
        case add_rows(rows, sum) do
          {:ok, sum} ->
            if next, do: sum_balances(authorized, card_id, next, sum), else: {:ok, sum}

          :error ->
            :error
        end

      {:error, _reason} ->
        :error
    end
  end

  defp add_rows(rows, sum) do
    Enum.reduce_while(rows, {:ok, sum}, fn row, {:ok, acc} ->
      case quantity_of(row) do
        {:ok, value} -> {:cont, {:ok, Decimal.add(acc, value)}}
        :error -> {:halt, :error}
      end
    end)
  end

  # The rows of `Letflow.Ledger.balances/4` carry atom keys. The column is `numeric(30,9)`, so the
  # value comes back as text; a value that is not a number at all fails closed.
  defp quantity_of(row) do
    case Map.get(row, :quantity) do
      %Decimal{} = value ->
        {:ok, value}

      text when is_binary(text) ->
        case Decimal.parse(text) do
          {value, _rest} -> {:ok, value}
          :error -> :error
        end

      _other ->
        :error
    end
  end

  defp line_key(%{kind: "kind_change"}), do: "asset_card_id"
  defp line_key(_spec), do: "asset_id"

  defp document_ids(prefix, spec, card_id) do
    key = line_key(spec)

    header_ids =
      Repo.all(
        from(l in Latest,
          where:
            l.entity_type == ^spec.line_type and not l.deleted and
              fragment("?->>? = ?", l.field_values, ^key, ^card_id),
          select: fragment("?->>'header_id'", l.field_values)
        ),
        prefix: prefix
      )
      |> Enum.flat_map(fn id ->
        case Ecto.UUID.cast(id) do
          {:ok, uuid} -> [uuid]
          :error -> []
        end
      end)
      |> Enum.uniq()

    headers(prefix, spec.type_key, header_ids)
  end

  defp headers(_prefix, _type, []), do: []

  defp headers(prefix, type, header_ids) do
    Repo.all(
      from(h in Latest,
        where: h.entity_type == ^type and not h.deleted and h.record_id in ^header_ids,
        select: fragment("?->>'document_id'", h.field_values)
      ),
      prefix: prefix
    )
    |> Enum.reject(&is_nil/1)
  end
end

defmodule Letflow.Modules.Stock.Conclusions do
  @moduledoc """
  T-4599 / BP-STOCK-01 slice S2 (design `docs/bp/stock/conclusions.md` section 4): the writes of the
  import and export conclusion register, over the managed types `stock_conclusion` and
  `stock_conclusion_item`. `create/3` and `update/4` write a draft, `register/4` registers it,
  `cancel/4` cancels a registered one with a reason and `delete/3` removes a draft. A registered
  conclusion keeps only `issued_by` and `note` editable; a cancelled one is read-only.

  `prefix` and `actor` come from the token on the server (INV-1). Every write runs in one
  transaction under a per-tenant advisory lock, which serialises the number-and-date uniqueness
  check and the state transitions, and writes one audit entry; a refusal writes nothing.

  X4 slice X1 (BP-STOCK-59) adds one thing to the delete: the files kept with the conclusion
  (`Letflow.Modules.Stock.ConclusionAttachments`) go with it, so a draft that is deleted leaves
  no file behind.

  Refusals: `:not_found` (an unknown conclusion, and an unknown, inactive or other-company item:
  INV-5), `{:conflict, reason}` (state or duplicate) and `{:unprocessable, reason, field}`.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.Attachments
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Modules.ReadApi
  alias Letflow.Modules.Stock
  alias Letflow.Repo

  @type_name "stock_conclusion"
  @item_type "stock_conclusion_item"
  # X4 slice X1 (BP-STOCK-59): the owner and the purpose of the files kept with a conclusion in
  # the core attachment service. They are the owner's own line in the registry of the service.
  @owner_kind "stock_conclusion"
  @purpose "scan"
  @keys ~w(number conclusion_date kind tnved_code valid_from valid_to issued_by note items)
  @free_keys ~w(issued_by note)
  @text_max %{"issued_by" => 500, "note" => 2000}
  @max_items 500
  @reason_max 500
  @audited ~w(number conclusion_date kind tnved_code valid_from valid_to state cancel_reason)

  @type result :: {:ok, map()} | {:error, term()}

  @doc "Creates a draft and returns its view."
  @spec create(String.t(), term(), String.t()) :: result()
  def create(prefix, body, actor) do
    tx(prefix, fn ->
      with {:ok, fv, items} <- parse(body),
           :ok <- check_items(prefix, items),
           :ok <- check_unique(prefix, fv, nil),
           fv = Map.put(fv, "state", "draft"),
           {:ok, id} <- write_record(:create, prefix, @type_name, nil, fv, actor),
           :ok <- create_items(prefix, id, items, actor) do
        audited(prefix, actor, "created", id, nil, fv, items)
      end
    end)
  end

  @doc "Replaces a draft (header and items); on a registered conclusion changes only `issued_by` and `note`."
  @spec update(String.t(), term(), term(), String.t()) :: result()
  def update(prefix, id, body, actor) do
    tx(prefix, fn ->
      with {:ok, id, old, rows} <- fetch(prefix, id),
           {:ok, fv, items} <- changed(prefix, id, old, rows, body) do
        save_change(prefix, id, {old, rows}, fv, items, actor)
      end
    end)
  end

  # A change of nothing writes nothing: no record version and no audit line.
  defp save_change(prefix, id, {old, rows}, fv, items, actor) do
    before = {old, item_ids(rows)}

    if before == {fv, items} do
      {:ok, view(id, fv, items)}
    else
      with {:ok, _} <- write_record(:update, prefix, @type_name, id, fv, actor),
           :ok <- replace_items(prefix, id, rows, items, actor) do
        audited(prefix, actor, "changed", id, before, fv, items)
      end
    end
  end

  @doc "Registers a draft that holds at least one item, every item still active."
  @spec register(String.t(), term(), term(), String.t()) :: result()
  def register(prefix, id, body, actor) do
    tx(prefix, fn ->
      with {:ok, id, old, rows} <- fetch(prefix, id),
           :ok <- keys_ok(body, []),
           :ok <- require_draft(old),
           items = item_ids(rows),
           :ok <- if(items == [], do: refuse("no_items", "items"), else: :ok),
           :ok <- check_items(prefix, items),
           fv = Map.put(old, "state", "registered"),
           {:ok, _} <- write_record(:update, prefix, @type_name, id, fv, actor) do
        audited(prefix, actor, "registered", id, {old, items}, fv, items)
      end
    end)
  end

  @doc "Cancels a registered conclusion; `body` is `{\"reason\"}`."
  @spec cancel(String.t(), term(), term(), String.t()) :: result()
  def cancel(prefix, id, body, actor) do
    tx(prefix, fn ->
      with {:ok, id, old, rows} <- fetch(prefix, id),
           :ok <- keys_ok(body, ["reason"]),
           :ok <- require_registered(old),
           {:ok, reason} <- reason(Map.get(body, "reason")),
           now = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
           fv =
             Map.merge(old, %{
               "state" => "cancelled",
               "cancelled_at" => now,
               "cancel_reason" => reason
             }),
           {:ok, _} <- write_record(:update, prefix, @type_name, id, fv, actor) do
        items = item_ids(rows)
        audited(prefix, actor, "cancelled", id, {old, items}, fv, items)
      end
    end)
  end

  @doc "Deletes a draft with its items and the files kept with it."
  @spec delete(String.t(), term(), String.t()) :: result()
  def delete(prefix, id, actor) do
    tx(prefix, fn ->
      with {:ok, id, old, rows} <- fetch(prefix, id),
           :ok <- require_draft(old),
           :ok <- delete_items(prefix, rows, actor),
           :ok <- delete_attachments(prefix, id, actor),
           {:ok, _} <- write_record(:delete, prefix, @type_name, id, nil, actor),
           :ok <- audit(prefix, actor, "deleted", id, snapshot(old, item_ids(rows)), nil) do
        {:ok, %{}}
      end
    end)
  end

  # X4 slice X1 (BP-STOCK-59): the files kept with a conclusion go with it -- a draft that is
  # deleted leaves no file behind. The links and the bytes go through the core attachment
  # service, under the owner of the conclusion, inside the register's own transaction.
  defp delete_attachments(prefix, id, actor) do
    owner = %{kind: @owner_kind, id: id}
    ctx = %{actor_id: actor, trace_id: nil}

    Enum.reduce_while(Attachments.list(prefix, owner, @purpose), :ok, fn link, :ok ->
      case Attachments.delete(prefix, owner, link.id, ctx, true) do
        {:ok, _link} -> {:cont, :ok}
        {:error, :not_found} -> {:cont, :ok}
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  # --- validation -------------------------------------------------------------------------------

  # An item already on the draft stays when it was made inactive since; registration checks it.
  defp changed(prefix, id, %{"state" => "draft"}, rows, body) do
    with {:ok, fv, items} <- parse(body),
         :ok <- check_items(prefix, items -- item_ids(rows)),
         :ok <- check_unique(prefix, fv, id) do
      {:ok, Map.put(fv, "state", "draft"), items}
    end
  end

  defp changed(_prefix, _id, %{"state" => "registered"} = old, rows, body) do
    with true <- object?(body) or field("body"),
         true <-
           Map.keys(body) -- @free_keys == [] or {:error, {:conflict, "conclusion_registered"}},
         {:ok, texts} <- texts(body) do
      fv = old |> Map.drop(Map.keys(body)) |> Map.merge(texts)
      {:ok, fv, item_ids(rows)}
    end
  end

  defp changed(_prefix, _id, _cancelled, _rows, _body),
    do: {:error, {:conflict, "conclusion_cancelled"}}

  defp require_draft(%{"state" => "draft"}), do: :ok
  defp require_draft(%{"state" => state}), do: {:error, {:conflict, "conclusion_" <> state}}

  defp require_registered(%{"state" => "registered"}), do: :ok

  defp require_registered(%{"state" => "draft"}),
    do: {:error, {:conflict, "conclusion_not_registered"}}

  defp require_registered(_), do: {:error, {:conflict, "conclusion_cancelled"}}

  defp parse(body) do
    with :ok <- keys_ok(body, @keys),
         {:ok, number} <- number(Map.get(body, "number")),
         {:ok, date} <- date(body, "conclusion_date"),
         {:ok, kind} <- kind(Map.get(body, "kind")),
         {:ok, code} <- tnved(Map.get(body, "tnved_code")),
         {:ok, from} <- date(body, "valid_from"),
         {:ok, to} <- date(body, "valid_to"),
         true <- Date.compare(to, from) != :lt or refuse("validity_order", "valid_to"),
         {:ok, texts} <- texts(body),
         {:ok, items} <- items(Map.get(body, "items", [])) do
      fv =
        Map.merge(texts, %{
          "number" => number,
          "conclusion_date" => Date.to_iso8601(date),
          "name" => "#{number} от #{Calendar.strftime(date, "%d.%m.%Y")}",
          "kind" => kind,
          "tnved_code" => code,
          "valid_from" => Date.to_iso8601(from),
          "valid_to" => Date.to_iso8601(to)
        })

      {:ok, fv, items}
    end
  end

  defp object?(body), do: is_map(body) and not is_struct(body)

  defp keys_ok(body, allowed) do
    case object?(body) && Map.keys(body) -- allowed do
      false -> field("body")
      [] -> :ok
      [key | _] -> refuse("field_not_allowed", key)
    end
  end

  # The byte bound runs before any per-character work (INV-8).
  defp number(v) when is_binary(v) and byte_size(v) <= 512 do
    with true <- String.valid?(v),
         trimmed = String.trim(v),
         false <- String.contains?(trimmed, <<0>>),
         true <- trimmed != "" and String.length(trimmed) <= 64 do
      {:ok, trimmed}
    else
      _ -> field("number")
    end
  end

  defp number(_), do: field("number")

  defp kind(kind) when kind in ["import", "export"], do: {:ok, kind}
  defp kind(_), do: field("kind")

  defp tnved(v) when is_binary(v) and byte_size(v) <= 64 do
    code = String.replace(v, " ", "")
    if code =~ ~r/\A[0-9]{4,10}\z/, do: {:ok, code}, else: field("tnved_code")
  end

  defp tnved(_), do: field("tnved_code")

  defp date(body, key) do
    with <<_::binary-size(10)>> = text <- Map.get(body, key),
         true <- text =~ ~r/\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/,
         {:ok, date} <- Date.from_iso8601(text) do
      {:ok, date}
    else
      _ -> field(key)
    end
  end

  # An absent, null or blank text is not stored.
  defp texts(body) do
    Enum.reduce_while(@free_keys, {:ok, %{}}, fn key, {:ok, acc} ->
      case text(Map.get(body, key), @text_max[key]) do
        {:ok, nil} -> {:cont, {:ok, acc}}
        {:ok, text} -> {:cont, {:ok, Map.put(acc, key, text)}}
        :error -> {:halt, field(key)}
      end
    end)
  end

  defp text(nil, _max), do: {:ok, nil}

  defp text(v, max) when is_binary(v) and byte_size(v) <= max do
    cond do
      not String.valid?(v) or String.contains?(v, <<0>>) -> :error
      String.trim(v) == "" -> {:ok, nil}
      true -> {:ok, String.trim(v)}
    end
  end

  defp text(_v, _max), do: :error

  defp items(list) when is_list(list) and length(list) <= @max_items do
    cond do
      not Enum.all?(list, &is_binary/1) -> field("items")
      not Enum.all?(list, &match?({:ok, _}, uuid(&1))) -> {:error, :not_found}
      true -> unique_items(Enum.map(list, &elem(uuid(&1), 1)))
    end
  end

  defp items(_), do: field("items")

  defp unique_items(ids) do
    if Enum.uniq(ids) == ids, do: {:ok, ids}, else: refuse("item_duplicate", "items")
  end

  defp uuid(v) when is_binary(v) and byte_size(v) == 36, do: Ecto.UUID.cast(v)
  defp uuid(_), do: :error

  defp check_items(prefix, ids) do
    if Enum.all?(ids, &ReadApi.active?(prefix, &1, ["catalog_item"])),
      do: :ok,
      else: {:error, :not_found}
  end

  defp reason(nil), do: refuse("reason_required", "reason")

  defp reason(v) when is_binary(v) and byte_size(v) > @reason_max,
    do: refuse("reason_too_long", "reason")

  defp reason(v) do
    case text(v, @reason_max) do
      {:ok, nil} -> refuse("reason_required", "reason")
      {:ok, text} -> {:ok, text}
      :error -> field("reason")
    end
  end

  defp check_unique(prefix, fv, except) do
    %{"number" => number, "conclusion_date" => date} = fv

    query =
      from(r in Latest,
        where:
          r.entity_type == ^@type_name and not r.deleted and
            fragment("?->>'number' = ?", r.field_values, ^number) and
            fragment("?->>'conclusion_date' = ?", r.field_values, ^date) and
            fragment("?->>'state' <> 'cancelled'", r.field_values),
        select: r.record_id
      )

    if Enum.all?(Repo.all(query, prefix: prefix), &(&1 == except)),
      do: :ok,
      else: {:error, {:conflict, "conclusion_duplicate"}}
  end

  defp field(key), do: refuse("field_invalid", key)
  defp refuse(reason, field), do: {:error, {:unprocessable, reason, field}}

  # --- storage ----------------------------------------------------------------------------------

  @doc false
  # The lock that serialises every change of the tenant's conclusions, held to the end of the
  # caller's transaction. The file writes take it too (T-5451).
  @spec lock!(String.t()) :: :ok
  def lock!(prefix) do
    Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
      prefix <> ":" <> @type_name
    ])

    :ok
  end

  defp tx(prefix, fun) do
    Repo.transaction(fn ->
      lock!(prefix)

      case fun.() do
        {:ok, value} -> value
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp fetch(prefix, id) do
    with {:ok, id} <- uuid(id),
         {:ok, record} <- ReadApi.lookup(prefix, id, [@type_name]) do
      rows =
        from(r in Latest,
          where:
            r.entity_type == ^@item_type and not r.deleted and
              fragment("?->>'conclusion_id' = ?", r.field_values, ^id),
          order_by: fragment("(?->>'line_no')::integer", r.field_values),
          select: {r.record_id, fragment("?->>'catalog_item_id'", r.field_values)}
        )
        |> Repo.all(prefix: prefix)

      {:ok, id, Map.drop(record, ["record_id", "entity_type"]), rows}
    else
      _ -> {:error, :not_found}
    end
  end

  defp item_ids(rows), do: Enum.map(rows, &elem(&1, 1))

  defp replace_items(prefix, id, rows, items, actor) do
    if item_ids(rows) == items do
      :ok
    else
      with :ok <- delete_items(prefix, rows, actor), do: create_items(prefix, id, items, actor)
    end
  end

  defp create_items(prefix, id, items, actor) do
    each(Enum.with_index(items, 1), fn {item, line_no} ->
      fv = %{"conclusion_id" => id, "catalog_item_id" => item, "line_no" => line_no}
      write_record(:create, prefix, @item_type, nil, fv, actor)
    end)
  end

  defp delete_items(prefix, rows, actor) do
    each(rows, fn {row_id, _item} ->
      write_record(:delete, prefix, @item_type, row_id, nil, actor)
    end)
  end

  defp each(list, fun) do
    Enum.reduce_while(list, :ok, fn entry, :ok ->
      case fun.(entry) do
        {:ok, _} -> {:cont, :ok}
        {:error, _} = error -> {:halt, error}
      end
    end)
  end

  defp write_record(kind, prefix, type, id, fv, actor) do
    attrs = %{entity_type: type, actor_id: actor, idempotency_key: Ecto.UUID.generate()}
    owner = ManagedTypes.owner_for!(Stock)

    result =
      case kind do
        :create ->
          # scope-all: SEC-518-R1 (stock module, tenant-wide conclusion types; own-record system path)
          Records.create_record(Map.put(attrs, :field_values, fv), prefix, owner)

        :update ->
          attrs = Map.merge(attrs, %{record_id: id, field_values: fv})

          # scope-all: SEC-518-R1 (stock module, tenant-wide conclusion types; own-record system path)
          Records.update_record(attrs, prefix, owner)

        :delete ->
          # scope-all: SEC-518-R1 (stock module, tenant-wide conclusion types; own-record system path)
          Records.delete_record(Map.put(attrs, :record_id, id), prefix, owner)
      end

    case result do
      {:ok, %{record: record}} -> {:ok, record.record_id}
      {:error, :definition_not_found} -> {:error, {:conflict, "definition_not_active"}}
      {:error, {:definition_not_found, _}} -> {:error, {:conflict, "definition_not_active"}}
      {:error, _} = error -> error
    end
  end

  # --- audit and view ---------------------------------------------------------------------------

  defp audited(prefix, actor, action, id, before, fv, items) do
    before_state = if before, do: snapshot(elem(before, 0), elem(before, 1))

    after_state = Map.merge(snapshot(fv, items), text_changes(before, fv))

    with :ok <- audit(prefix, actor, action, id, before_state, after_state) do
      {:ok, view(id, fv, items)}
    end
  end

  defp view(id, fv, items), do: Map.merge(fv, %{"id" => id, "items" => items})

  defp text_changes(nil, _fv), do: %{}

  defp text_changes({old, _items}, fv) do
    case Enum.filter(@free_keys, &(Map.get(old, &1) != Map.get(fv, &1))) do
      [] -> %{}
      keys -> %{"text_changed" => keys}
    end
  end

  # The note and the issuing authority are free text: the audit entry names them, not their text.
  defp snapshot(fv, items), do: fv |> Map.take(@audited) |> Map.put("items", items)

  defp audit(prefix, actor, action, id, before_state, after_state) do
    entry = %{
      actor_id: actor,
      action: "stock_conclusion." <> action,
      resource_type: @type_name,
      resource_id: id,
      before_state: before_state,
      after_state: after_state
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  end
end

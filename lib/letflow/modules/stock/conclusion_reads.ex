defmodule Letflow.Modules.Stock.ConclusionReads do
  @moduledoc """
  T-4600 / BP-STOCK-57 slice S3 (design `docs/bp/stock/conclusions.md` sections 4, 5 and 9): the reads of
  the import and export conclusion register. `list/3` answers one page of the filtered register with
  the total, `get/3` one conclusion with its items and its history (the audit lines the writes of
  `Letflow.Modules.Stock.Conclusions` leave).

  Validity is computed, never stored (`validity/3`): only a registered conclusion has one. `today` is
  the caller's argument (the route passes the day of the tenant), so the borders are testable.

  `prefix` comes from the token on the server (INV-1). All values are bound parameters (INV-7); an
  unknown query value is `{:error, :invalid_filter}`, an unknown or other-company conclusion
  `{:error, :not_found}` (INV-5), and an unknown item filter matches nothing.
  """

  import Ecto.Query, only: [from: 2, dynamic: 2]

  alias Letflow.Audit
  alias Letflow.Entities.Record.Latest
  alias Letflow.Identity
  alias Letflow.Identity.TenantSettings
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @type_name "stock_conclusion"
  @item_type "stock_conclusion_item"

  @keys ~w(kind state validity item search sort dir page limit)
  @enums %{
    "kind" => ~w(import export),
    "state" => ~w(draft registered cancelled all),
    "validity" => ~w(not_yet_valid valid ending expired),
    "sort" => ~w(valid_to number conclusion_date kind),
    "dir" => ~w(asc desc)
  }
  @default_limit 50
  @max_limit 200
  @max_page 100_000
  @search_max_bytes 256
  @history_limit 200
  @header ~w(number conclusion_date name kind tnved_code valid_from valid_to issued_by note state cancelled_at cancel_reason)

  @doc """
  The number of days before the end date from which a conclusion reads as `ending`.

  T-4605 (slice S8 of `docs/bp/stock/conclusions.md` section 6): the window is the company's own
  setting `"stock.conclusion_warning_days"`; absent it is 30 days. The setting belongs to the
  tenant the prefix names, so the "ending" pill and the validity filter of the register agree with
  the mail of the expiry sweep (S9), which reads the same setting.

  The prefix is inverted to the tenant id on the server (`Letflow.TenantProvisioning
  .tenant_id_for_schema_name/1`), never read from the request, and the settings row of THAT tenant
  is the only row read (INV-1, INV-10). The number comes from
  `Letflow.Identity.TenantSettings.conclusion_warning_days/1`, the one place that holds the
  default, so a value that never passed the write-time validation reads as the default too.
  """
  @spec warning_days(String.t()) :: pos_integer()
  def warning_days(prefix) when is_binary(prefix) do
    {days, _recipients} = warning_settings(prefix)
    days
  end

  @doc """
  The warning settings of the company: the window in days and the users it named.

  T-4606 (slice S9 of `docs/bp/stock/conclusions.md` section 6): the expiry sweep of the
  register warns the users of `stock.conclusion_warning_user_ids` about a conclusion that ends
  within `stock.conclusion_warning_days` days. Both values come from the settings row of the
  tenant the prefix names -- the same row the register reads its own days from -- so the mail and
  the "ending" pill of the register cannot disagree.
  """
  @spec warning_settings(String.t()) :: {pos_integer(), [String.t()]}
  def warning_settings(prefix) when is_binary(prefix) do
    settings = settings_of(prefix)

    {TenantSettings.conclusion_warning_days(settings),
     TenantSettings.conclusion_warning_user_ids(settings)}
  end

  defp settings_of(prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, tenant} <- Identity.get_tenant(tenant_id) do
      tenant.settings
    else
      _other -> nil
    end
  end

  @doc "The validity of a conclusion on `today` with `days` of warning; `nil` unless it is registered."
  @spec validity(map(), Date.t(), pos_integer()) :: String.t() | nil
  def validity(%{"state" => "registered", "valid_from" => from, "valid_to" => to}, today, days) do
    from = Date.from_iso8601!(from)
    to = Date.from_iso8601!(to)

    cond do
      Date.compare(today, from) == :lt -> "not_yet_valid"
      Date.compare(today, to) == :gt -> "expired"
      Date.diff(to, today) <= days -> "ending"
      true -> "valid"
    end
  end

  def validity(_fields, _today, _days), do: nil

  @doc """
  One page of the register. `params` are the query parameters as strings. Without `state` the
  cancelled conclusions are hidden (`state=all` shows them); the default order is the end date,
  nearest first. `total` counts every match, not the page.
  """
  @spec list(String.t(), map(), Date.t()) :: {:ok, map()} | {:error, :invalid_filter}
  def list(prefix, params, today) do
    days = warning_days(prefix)

    with {:ok, opts} <- parse(params) do
      query =
        from(r in Latest, where: r.entity_type == ^@type_name and not r.deleted)
        |> state_filter(opts["state"])
        |> kind_filter(opts["kind"])
        |> validity_filter(opts["validity"], today, days)
        |> item_filter(opts["item"])
        |> search_filter(opts["search"])

      total = Repo.aggregate(query, :count, prefix: prefix)
      %{"page" => page, "limit" => limit} = opts
      order = order(opts["sort"], opts["dir"])

      found =
        from(r in query,
          order_by: ^order,
          limit: ^limit,
          offset: ^((page - 1) * limit),
          select: {r.record_id, r.field_values}
        )
        |> Repo.all(prefix: prefix)

      counts = item_counts(prefix, Enum.map(found, &elem(&1, 0)))

      rows =
        Enum.map(found, fn {id, fields} ->
          id
          |> header(fields, today, days)
          |> Map.put("item_count", Map.get(counts, id, 0))
        end)

      {:ok, %{"rows" => rows, "total" => total, "page" => page, "limit" => limit}}
    end
  end

  @doc "One conclusion with its items in line order and its history, newest line first."
  @spec get(String.t(), term(), Date.t()) :: {:ok, map()} | {:error, :not_found}
  def get(prefix, id, today) do
    with {:ok, fields} <- ReadApi.lookup(prefix, id, [@type_name]) do
      id = fields["record_id"]

      view =
        id
        |> header(fields, today, warning_days(prefix))
        |> Map.merge(%{"items" => items(prefix, id)})
        |> Map.merge(history(prefix, id))

      {:ok, view}
    end
  end

  # --- parameters -------------------------------------------------------------------------------

  defp parse(params) do
    defaults = %{"sort" => "valid_to", "dir" => "asc", "page" => 1, "limit" => @default_limit}

    Enum.reduce_while(params, {:ok, defaults}, fn {key, value}, {:ok, acc} ->
      case key in @keys && param(key, value) do
        {:ok, parsed} -> {:cont, {:ok, Map.put(acc, key, parsed)}}
        _ -> {:halt, {:error, :invalid_filter}}
      end
    end)
  end

  defp param("page", value), do: whole(value, @max_page)
  defp param("limit", value), do: whole(value, @max_limit)

  defp param("item", value) when is_binary(value) and byte_size(value) == 36,
    do: Ecto.UUID.cast(value)

  # The byte bound runs before any per-character work (INV-8); Postgres refuses a NUL byte.
  defp param("search", value) when is_binary(value) and byte_size(value) <= @search_max_bytes do
    if String.valid?(value) and not String.contains?(value, <<0>>),
      do: {:ok, String.trim(value)},
      else: :error
  end

  defp param(key, value) do
    if value in Map.get(@enums, key, []), do: {:ok, value}, else: :error
  end

  defp whole(value, max) when is_binary(value) and byte_size(value) <= 6 do
    case Integer.parse(value) do
      {n, ""} when n >= 1 and n <= max -> {:ok, n}
      _ -> :error
    end
  end

  defp whole(_value, _max), do: :error

  # --- filters ----------------------------------------------------------------------------------

  defp state_filter(query, "all"), do: query

  defp state_filter(query, nil),
    do: from(r in query, where: fragment("?->>'state' <> 'cancelled'", r.field_values))

  defp state_filter(query, state),
    do: from(r in query, where: fragment("?->>'state' = ?", r.field_values, ^state))

  defp kind_filter(query, nil), do: query

  defp kind_filter(query, kind),
    do: from(r in query, where: fragment("?->>'kind' = ?", r.field_values, ^kind))

  # The same borders as `validity/3`; ISO dates compare as text.
  defp validity_filter(query, nil, _today, _days), do: query

  defp validity_filter(query, validity, today, days) do
    now = Date.to_iso8601(today)
    edge = today |> Date.add(days) |> Date.to_iso8601()
    query = state_filter(query, "registered")

    case validity do
      "not_yet_valid" ->
        from(r in query, where: fragment("?->>'valid_from' > ?", r.field_values, ^now))

      "expired" ->
        from(r in query,
          where:
            fragment("?->>'valid_from' <= ?", r.field_values, ^now) and
              fragment("?->>'valid_to' < ?", r.field_values, ^now)
        )

      "ending" ->
        from(r in query,
          where:
            fragment("?->>'valid_from' <= ?", r.field_values, ^now) and
              fragment("?->>'valid_to' >= ?", r.field_values, ^now) and
              fragment("?->>'valid_to' <= ?", r.field_values, ^edge)
        )

      "valid" ->
        from(r in query,
          where:
            fragment("?->>'valid_from' <= ?", r.field_values, ^now) and
              fragment("?->>'valid_to' > ?", r.field_values, ^edge)
        )
    end
  end

  defp item_filter(query, nil), do: query

  defp item_filter(query, item) do
    ids =
      from(i in Latest,
        where:
          i.entity_type == ^@item_type and not i.deleted and
            fragment("?->>'catalog_item_id' = ?", i.field_values, ^item),
        select: fragment("?->>'conclusion_id'", i.field_values)
      )

    from(r in query, where: fragment("?::text", r.record_id) in subquery(ids))
  end

  defp search_filter(query, search) when search in [nil, ""], do: query

  defp search_filter(query, search) do
    items =
      from(c in Latest,
        where:
          c.entity_type == "catalog_item" and not c.deleted and
            (fragment("strpos(lower(?->>'code'), lower(?)) > 0", c.field_values, ^search) or
               fragment("strpos(lower(?->>'name'), lower(?)) > 0", c.field_values, ^search)),
        select: fragment("?::text", c.record_id)
      )

    by_item =
      from(i in Latest,
        where:
          i.entity_type == ^@item_type and not i.deleted and
            fragment("?->>'catalog_item_id'", i.field_values) in subquery(items),
        select: fragment("?->>'conclusion_id'", i.field_values)
      )

    code = code_prefix(search)

    from(r in query,
      where:
        fragment("strpos(lower(?->>'number'), lower(?)) > 0", r.field_values, ^search) or
          fragment("starts_with(?->>'tnved_code', ?)", r.field_values, ^code) or
          fragment("?::text", r.record_id) in subquery(by_item)
    )
  end

  # The stored code is digits only: typed spaces are dropped, and `-` is the prefix of no code.
  defp code_prefix(search) do
    code = String.replace(search, " ", "")

    if code =~ ~r/\A[0-9]{1,10}\z/, do: code, else: "-"
  end

  defp order(sort, dir) do
    direction = if dir == "desc", do: :desc, else: :asc

    [
      {direction, dynamic([r], fragment("?->>?", r.field_values, type(^sort, :string)))},
      {:asc, dynamic([r], r.record_id)}
    ]
  end

  # --- views ------------------------------------------------------------------------------------

  defp header(id, fields, today, days) do
    fields
    |> Map.take(@header)
    |> Map.merge(%{"id" => id, "validity" => validity(fields, today, days)})
  end

  defp item_counts(_prefix, []), do: %{}

  defp item_counts(prefix, ids) do
    from(i in Latest,
      where:
        i.entity_type == ^@item_type and not i.deleted and
          fragment("?->>'conclusion_id'", i.field_values) in ^ids,
      group_by: fragment("1"),
      select: {fragment("?->>'conclusion_id'", i.field_values), count()}
    )
    |> Repo.all(prefix: prefix)
    |> Map.new()
  end

  # An item made inactive or deleted since stays on its conclusion, marked by `active: false`.
  defp items(prefix, id) do
    ids =
      from(i in Latest,
        where:
          i.entity_type == ^@item_type and not i.deleted and
            fragment("?->>'conclusion_id' = ?", i.field_values, ^id),
        order_by: fragment("(?->>'line_no')::integer", i.field_values),
        select: fragment("?->>'catalog_item_id'", i.field_values)
      )
      |> Repo.all(prefix: prefix)

    items = records(prefix, "catalog_item", ids)
    uoms = records(prefix, "catalog_uom", for({_, {f, _}} <- items, do: f["base_uom_id"]))

    Enum.map(ids, fn item_id ->
      {fields, deleted} = Map.get(items, item_id, {%{}, true})
      {uom, _} = Map.get(uoms, fields["base_uom_id"], {%{}, true})

      %{
        "id" => item_id,
        "code" => fields["code"],
        "name" => fields["name"],
        "unit" => uom["code"],
        "active" => not deleted and fields["active"] == true
      }
    end)
  end

  defp records(prefix, type, ids) do
    ids = for id <- Enum.uniq(ids), match?({:ok, _}, Ecto.UUID.cast(id)), do: id

    from(r in Latest,
      where: r.entity_type == ^type and r.record_id in ^ids,
      select: {r.record_id, {r.field_values, r.deleted}}
    )
    |> Repo.all(prefix: prefix)
    |> Map.new()
  end

  defp history(prefix, id) do
    {:ok, %{items: entries, has_more: more}} =
      Audit.list_entries(%{
        prefix: prefix,
        page_size: @history_limit,
        resource_type: @type_name,
        resource_id: id
      })

    actors = entries |> Enum.map(& &1.actor_id) |> Enum.reject(&is_nil/1) |> Enum.uniq()
    names = Audit.user_names(actors, prefix)

    lines =
      Enum.map(entries, fn entry ->
        %{
          "action" => String.replace_prefix(entry.action, "stock_conclusion.", ""),
          "at" => DateTime.to_iso8601(entry.timestamp),
          "actor_id" => entry.actor_id,
          "actor_name" => Map.get(names, entry.actor_id),
          "before" => entry.before_state,
          "after" => entry.after_state
        }
      end)

    %{"history" => lines, "history_truncated" => more}
  end
end

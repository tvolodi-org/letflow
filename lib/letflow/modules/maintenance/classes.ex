defmodule Letflow.Modules.Maintenance.Classes do
  @moduledoc """
  M-6 (REQ-914, BP-MAINTENANCE-24, owner D-269/D-244): the equipment classes of module `maintenance`,
  the link of an asset card to a class with per-card exceptions, and the derived plan of a card.

  A class (`maintenance_class`) holds a template of work types, each with its own period
  (`day` or `month`). A card is linked to at most one class through a `maintenance_card_class` record
  (one per card, never deleted: unlinking sets `class_id` to null and clears the exceptions). The
  exceptions of a card refer to a work type by its `key`: `%{"excluded" => true}` or its own
  `%{"period_value" => n, "period_unit" => u}`. Both types answer 403 `entity_type_managed` on the
  generic routes: this module is their only writer (through `Letflow.Entities.Records` with the module
  authority, as `Requests`). Nothing posts to a register or ledger: classes and links are master data.

  `card_plan/3` derives the plan on read with `Letflow.Modules.Maintenance.Combine` and the company
  mode of `Letflow.Modules.Maintenance.Settings`; plan items are not stored in this slice (M-7).
  `card_class/2` reads the stored link of a card (the class, the exceptions, the date of the link),
  so a reader sees what is stored and not what the plan derives.

  Refusals (nothing written): `:code_invalid`, `:name_required`, `:work_types_invalid`,
  `:work_type_invalid`, `:work_type_key_duplicate`, `{:field_not_allowed, key}`, `:class_code_taken`
  (409), `:asset_card_not_found`, `:asset_card_inactive`, `:class_not_found`, `:class_inactive`,
  `:exception_invalid`, `:card_has_class` (409), `:invalid_range`, `:invalid_filter`, `:not_found`.
  A tenant that has not upgraded to 0.7.0 has no active definition of the two types: that is
  `:definition_not_active` (409), never a 500. The tenant is `prefix` from the token (INV-1).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.Entities.ImportRow
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.EventStore.IdempotencyRecord
  alias Letflow.Identity
  alias Letflow.Identity.TenantTimezone
  alias Letflow.Modules.Maintenance.Combine
  alias Letflow.Modules.Maintenance.Settings
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @class_type "maintenance_class"
  @link_type "maintenance_card_class"
  @code_re ~r/\A[A-Za-z0-9_.-]{1,32}\z/
  @key_re ~r/\A[a-z0-9_]{1,32}\z/
  @wt_keys ~w(key name period_value period_unit checklist)
  @max_work_types 20
  @max_name 200
  @max_checklist 4000
  @default_limit 50
  @max_limit 200
  @max_span_days 731

  # --- classes ----------------------------------------------------------------------------------

  @doc "Creates a class: `code`, `name`, `work_types`."
  @spec create(String.t(), map(), map()) :: {:ok, map()} | {:error, term()}
  def create(prefix, attrs, opts) when is_binary(prefix) and is_map(attrs) and is_map(opts) do
    actor = Map.fetch!(opts, :actor_id)

    with :ok <- only_keys(attrs, ~w(code name work_types)),
         {:ok, code} <- check_code(attrs["code"]),
         {:ok, name} <- check_name(attrs["name"]),
         {:ok, wts} <- check_work_types(attrs["work_types"]),
         key = opts[:idempotency_key],
         replay? = replay?(prefix, key),
         :ok <- if(replay?, do: :ok, else: code_free(prefix, code, nil)) do
      fv = %{"code" => code, "name" => name, "work_types" => wts, "active" => true}

      # A claimed key goes to Records alone: it answers the original record and writes nothing.
      with {:ok, id} <- write(:create, prefix, @class_type, nil, fv, actor, key),
           {:ok, row} <- fetch(prefix, @class_type, id),
           :ok <-
             if(replay?,
               do: :ok,
               else: audit(prefix, actor, "maintenance_class.created", @class_type, id, nil, row)
             ) do
        {:ok, class_view(row, 0)}
      end
    end
  end

  @doc "Replaces `name`, `work_types` and `active` of a class (the code never changes)."
  @spec update(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def update(prefix, id, attrs, opts) when is_binary(prefix) and is_map(attrs) do
    actor = Map.fetch!(opts, :actor_id)

    with {:ok, row} <- fetch(prefix, @class_type, id),
         :ok <- only_keys(attrs, ~w(name work_types active)),
         {:ok, name} <- check_name(attrs["name"]),
         {:ok, wts} <- check_work_types(attrs["work_types"]),
         {:ok, active} <- check_active(attrs["active"]) do
      fv = Map.merge(row.field_values, %{"name" => name, "work_types" => wts, "active" => active})

      with {:ok, _} <- write(:update, prefix, @class_type, row.record_id, fv, actor, nil),
           {:ok, after_row} <- fetch(prefix, @class_type, row.record_id),
           :ok <-
             audit(
               prefix,
               actor,
               "maintenance_class.updated",
               @class_type,
               row.record_id,
               row,
               after_row
             ) do
        {:ok, class_view(after_row, card_count(prefix, row.record_id))}
      end
    end
  end

  @doc "One class with the number of cards linked to it."
  @spec get(String.t(), term()) :: {:ok, map()} | {:error, :not_found}
  def get(prefix, id) when is_binary(prefix) do
    with {:ok, row} <- fetch(prefix, @class_type, id),
         do: {:ok, class_view(row, card_count(prefix, row.record_id))}
  end

  @doc "Classes sorted by code. `params`: `active`, `limit`, `cursor` (the last code)."
  @spec list(String.t(), map()) :: {:ok, map()} | {:error, :invalid_filter}
  def list(prefix, params) when is_binary(prefix) and is_map(params) do
    with :ok <-
           if(Enum.all?(Map.keys(params), &(&1 in ~w(active limit cursor))),
             do: :ok,
             else: {:error, :invalid_filter}
           ),
         {:ok, active} <- active_param(params),
         {:ok, limit} <- limit_param(params),
         {:ok, cursor} <- cursor_param(params) do
      rows =
        from(l in Latest,
          where: l.entity_type == @class_type and l.deleted == false,
          order_by: [asc: fragment("?->>'code'", l.field_values)],
          limit: ^(limit + 1)
        )
        |> where_active(active)
        |> where_cursor(cursor)
        |> Repo.all(prefix: prefix)

      {page, rest} = Enum.split(rows, limit)
      next = if rest == [], do: nil, else: List.last(page).field_values["code"]
      {:ok, %{rows: Enum.map(page, &class_view(&1, nil)), next_cursor: next}}
    end
  end

  defp active_param(params) do
    case Map.fetch(params, "active") do
      :error -> {:ok, nil}
      {:ok, "true"} -> {:ok, true}
      {:ok, "false"} -> {:ok, false}
      _ -> {:error, :invalid_filter}
    end
  end

  defp limit_param(params) do
    case Map.fetch(params, "limit") do
      :error ->
        {:ok, @default_limit}

      {:ok, text} when is_binary(text) ->
        case Integer.parse(text) do
          {n, ""} when n in 1..@max_limit -> {:ok, n}
          _ -> {:error, :invalid_filter}
        end

      _ ->
        {:error, :invalid_filter}
    end
  end

  defp cursor_param(params) do
    case Map.fetch(params, "cursor") do
      :error -> {:ok, nil}
      {:ok, c} when is_binary(c) and byte_size(c) <= 64 -> {:ok, c}
      _ -> {:error, :invalid_filter}
    end
  end

  defp where_active(q, nil), do: q

  defp where_active(q, active),
    do: from(l in q, where: fragment("(?->>'active')::boolean = ?", l.field_values, ^active))

  defp where_cursor(q, nil), do: q

  defp where_cursor(q, code),
    do: from(l in q, where: fragment("?->>'code' > ?", l.field_values, ^code))

  # --- the link of a card ----------------------------------------------------------------------

  @doc """
  Links the card to a class (or unlinks it with `class_id: nil`) and stores its exceptions. The same
  class again updates the exceptions; another class is `:card_has_class` (unlink first).
  """
  @spec link_card(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def link_card(prefix, card_id, attrs, opts) when is_binary(prefix) and is_map(attrs) do
    actor = Map.fetch!(opts, :actor_id)

    with :ok <- only_keys(attrs, ~w(class_id exceptions)),
         {:ok, card} <- find_card(prefix, card_id),
         {:ok, existing} <- find_link(prefix, card["record_id"]),
         {:ok, plan} <- link_plan(prefix, card, existing, attrs) do
      store_link(prefix, card["record_id"], existing, plan, actor)
    end
  end

  @doc """
  The stored link of a card: the class it is linked to, the exceptions of the card (a work it
  excludes or the period of its own), the date of the link and the anchors of the planner's series
  (M-9). A card that is not linked answers an empty link. A card of another tenant and an unknown
  id answer `:not_found` (the same answer for both, INV-5).
  """
  @spec card_class(String.t(), term()) :: {:ok, map()} | {:error, :not_found}
  def card_class(prefix, card_id) when is_binary(prefix) do
    with {:ok, card} <- find_card_or_not_found(prefix, card_id),
         {:ok, link} <- find_link(prefix, card["record_id"]) do
      {:ok, link_view_of(link, card["record_id"])}
    end
  end

  # Unlink: allowed on an inactive card and on a card that has no link record (nothing to write).
  defp link_plan(_prefix, _card, existing, %{"class_id" => nil}) do
    case existing do
      nil -> {:ok, :noop}
      _ -> {:ok, %{class_id: nil, exceptions: %{}}}
    end
  end

  defp link_plan(prefix, card, existing, %{"class_id" => class_id} = attrs) do
    with :ok <- if(card["active"] == true, do: :ok, else: {:error, :asset_card_inactive}),
         {:ok, class} <- find_class(prefix, class_id),
         :ok <- if(class.field_values["active"] == true, do: :ok, else: {:error, :class_inactive}),
         :ok <- same_class(existing, class.record_id),
         {:ok, exceptions} <-
           check_exceptions(Map.get(attrs, "exceptions", %{}), class.field_values["work_types"]) do
      {:ok, %{class_id: class.record_id, exceptions: exceptions}}
    end
  end

  defp link_plan(_prefix, _card, _existing, _attrs), do: {:error, :class_not_found}

  defp same_class(nil, _id), do: :ok

  defp same_class(%Latest{field_values: fv}, id) do
    case Map.get(fv, "class_id") do
      nil -> :ok
      ^id -> :ok
      _other -> {:error, :card_has_class}
    end
  end

  defp store_link(prefix, card_record_id, _existing, :noop, _actor),
    do: link_view(prefix, card_record_id)

  defp store_link(prefix, card_record_id, existing, %{class_id: class_id, exceptions: ex}, actor) do
    linked_on =
      if(class_id,
        do: Date.to_iso8601(today(prefix)),
        else: existing && existing.field_values["linked_on"]
      )

    # A null is not a date: an unset `linked_on` is left out of the record.
    fv =
      %{"asset_card_id" => card_record_id, "exceptions" => ex}
      |> then(&if(class_id, do: Map.put(&1, "class_id", class_id), else: &1))
      |> then(&if(linked_on, do: Map.put(&1, "linked_on", linked_on), else: &1))
      |> keep_anchors(existing, class_id)

    result =
      case existing do
        nil -> write(:create, prefix, @link_type, nil, fv, actor, nil)
        %Latest{} = row -> write(:update, prefix, @link_type, row.record_id, fv, actor, nil)
      end

    with {:ok, id} <- result,
         {:ok, row} <- fetch(prefix, @link_type, id),
         :ok <-
           audit(prefix, actor, "maintenance_card_class.linked", @link_type, id, existing, row) do
      {:ok, link_view_of(row, card_record_id)}
    end
  end

  # M-9 (REQ-924): a planner's series anchors survive a re-link to the SAME class; any other change drops them.
  defp keep_anchors(fv, %Latest{field_values: old}, class_id) when is_binary(class_id) do
    case old do
      %{"class_id" => ^class_id, "work_anchors" => %{} = anchors} when anchors != %{} ->
        Map.put(fv, "work_anchors", anchors)

      _ ->
        fv
    end
  end

  defp keep_anchors(fv, _existing, _class_id), do: fv

  defp link_view(prefix, card_record_id) do
    case find_link(prefix, card_record_id) do
      {:ok, %Latest{} = row} -> {:ok, link_view_of(row, card_record_id)}
      _ -> {:ok, link_view_of(nil, card_record_id)}
    end
  end

  # A card that is not linked: the empty link, with the keys of a stored one.
  defp link_view_of(nil, card_record_id) do
    %{
      "card_id" => card_record_id,
      "class_id" => nil,
      "exceptions" => %{},
      "linked_on" => nil,
      "work_anchors" => %{}
    }
  end

  defp link_view_of(%Latest{field_values: fv}, _card_record_id) do
    %{
      "card_id" => fv["asset_card_id"],
      "class_id" => fv["class_id"],
      "exceptions" => fv["exceptions"] || %{},
      "linked_on" => fv["linked_on"],
      "work_anchors" => fv["work_anchors"] || %{}
    }
  end

  # --- the derived plan -------------------------------------------------------------------------

  @doc """
  The effective plan of a card: its class, effective works and the due entries between `from` and
  `until` (ISO dates; default `from` = the date of the link, `until` = `from` + 365 days) combined by
  the company mode. An unlinked card answers an empty plan.
  """
  @spec card_plan(String.t(), term(), map()) :: {:ok, map()} | {:error, term()}
  def card_plan(prefix, card_id, params) when is_binary(prefix) and is_map(params) do
    with :ok <- only_keys_filter(params, ~w(from until)),
         {:ok, card} <- find_card_or_not_found(prefix, card_id),
         {:ok, link} <- find_link(prefix, card["record_id"]) do
      mode = Settings.combine_mode(prefix)
      build_plan(prefix, card["record_id"], link, mode, params)
    end
  end

  defp build_plan(prefix, card_id, link, mode, params) do
    with %Latest{field_values: %{"class_id" => class_id} = lfv} when is_binary(class_id) <- link,
         {:ok, class} <- fetch(prefix, @class_type, class_id),
         {:ok, from} <-
           date_param(params, "from", lfv["linked_on"] || Date.to_iso8601(today(prefix))),
         {:ok, until} <- date_param(params, "until", Date.to_iso8601(Date.shift(from, day: 365))),
         :ok <- check_range(from, until) do
      works =
        class.field_values["work_types"]
        |> Combine.effective_works(lfv["exceptions"] || %{})
        |> Combine.with_anchors(lfv["work_anchors"] || %{})

      anchor = anchor(lfv, from)

      {:ok,
       %{
         "card_id" => card_id,
         "class" => %{
           "id" => class.record_id,
           "code" => class.field_values["code"],
           "name" => class.field_values["name"]
         },
         "combine_mode" => mode,
         "works" => works,
         "due" => Combine.due(works, mode, %{anchor: anchor, from: from, until: until})
       }}
    else
      {:error, _} = error ->
        error

      _unlinked ->
        with {:ok, from} <- date_param(params, "from", Date.to_iso8601(today(prefix))),
             {:ok, until} <-
               date_param(params, "until", Date.to_iso8601(Date.shift(from, day: 365))),
             :ok <- check_range(from, until) do
          {:ok,
           %{
             "card_id" => card_id,
             "class" => nil,
             "combine_mode" => mode,
             "works" => [],
             "due" => []
           }}
        end
    end
  end

  # The anchor is the date of the link, so a change of the preview range does not move the due dates.
  defp anchor(%{"linked_on" => on}, _from) when is_binary(on) do
    case Date.from_iso8601(on) do
      {:ok, date} -> date
      _ -> Date.utc_today()
    end
  end

  defp anchor(_lfv, from), do: from

  defp date_param(params, key, default) do
    case Map.get(params, key, default) do
      text when is_binary(text) and byte_size(text) <= 10 ->
        case Date.from_iso8601(text) do
          {:ok, date} -> {:ok, date}
          _ -> {:error, :invalid_range}
        end

      _ ->
        {:error, :invalid_range}
    end
  end

  defp check_range(from, until) do
    span = Date.diff(until, from)
    if span >= 0 and span <= @max_span_days, do: :ok, else: {:error, :invalid_range}
  end

  defp only_keys_filter(params, allowed),
    do: if(Enum.all?(Map.keys(params), &(&1 in allowed)), do: :ok, else: {:error, :invalid_range})

  # --- checks -----------------------------------------------------------------------------------

  defp only_keys(attrs, allowed) do
    case Enum.find(Map.keys(attrs), &(&1 not in allowed and not ImportRow.extension_key?(&1))) do
      nil -> :ok
      key -> {:error, {:field_not_allowed, to_string(key)}}
    end
  end

  defp check_code(code) when is_binary(code) and byte_size(code) <= 32 do
    if Regex.match?(@code_re, code), do: {:ok, code}, else: {:error, :code_invalid}
  end

  defp check_code(_other), do: {:error, :code_invalid}

  defp check_name(text) when is_binary(text) do
    cond do
      byte_size(text) > @max_name * 4 + 64 -> {:error, :name_required}
      not String.valid?(text) -> {:error, :name_required}
      String.trim(text) == "" -> {:error, :name_required}
      String.length(String.trim(text)) > @max_name -> {:error, :name_required}
      true -> {:ok, String.trim(text)}
    end
  end

  defp check_name(_other), do: {:error, :name_required}

  defp check_active(value) when is_boolean(value), do: {:ok, value}
  defp check_active(_other), do: {:error, {:field_invalid, "active"}}

  defp check_work_types(list)
       when is_list(list) and list != [] and length(list) <= @max_work_types do
    with {:ok, wts} <- map_all(list, &check_work_type/1),
         keys = Enum.map(wts, & &1["key"]),
         true <- length(Enum.uniq(keys)) == length(keys) do
      {:ok, wts}
    else
      false -> {:error, :work_type_key_duplicate}
      {:error, _} = error -> error
    end
  end

  defp check_work_types(_other), do: {:error, :work_types_invalid}

  defp map_all(list, fun) do
    Enum.reduce_while(list, {:ok, []}, fn item, {:ok, acc} ->
      case fun.(item) do
        {:ok, value} -> {:cont, {:ok, [value | acc]}}
        {:error, _} = error -> {:halt, error}
      end
    end)
    |> case do
      {:ok, acc} -> {:ok, Enum.reverse(acc)}
      error -> error
    end
  end

  defp check_work_type(%{} = wt) do
    with true <- Enum.all?(Map.keys(wt), &(&1 in @wt_keys)),
         key when is_binary(key) <- wt["key"],
         true <- byte_size(key) <= 32 and Regex.match?(@key_re, key),
         {:ok, name} <- check_wt_name(wt["name"]),
         {:ok, v, u} <- check_period(wt["period_value"], wt["period_unit"]),
         {:ok, checklist} <- check_checklist(Map.get(wt, "checklist")) do
      {:ok,
       %{
         "key" => key,
         "name" => name,
         "period_value" => v,
         "period_unit" => u,
         "checklist" => checklist
       }}
    else
      _ -> {:error, :work_type_invalid}
    end
  end

  defp check_work_type(_other), do: {:error, :work_type_invalid}

  defp check_wt_name(text) do
    case check_name(text) do
      {:ok, name} -> {:ok, name}
      _ -> :error
    end
  end

  defp check_period(v, "day") when is_integer(v) and v in 1..3650, do: {:ok, v, "day"}
  defp check_period(v, "month") when is_integer(v) and v in 1..120, do: {:ok, v, "month"}
  defp check_period(_v, _u), do: :error

  defp check_checklist(nil), do: {:ok, ""}

  defp check_checklist(text) when is_binary(text) and byte_size(text) <= @max_checklist,
    do: {:ok, text}

  defp check_checklist(_other), do: :error

  defp check_exceptions(%{} = ex, work_types) do
    keys = Enum.map(work_types, & &1["key"])

    Enum.reduce_while(ex, {:ok, %{}}, fn {key, value}, {:ok, acc} ->
      case {key in keys, check_exception(value)} do
        {true, {:ok, v}} -> {:cont, {:ok, Map.put(acc, key, v)}}
        _ -> {:halt, {:error, :exception_invalid}}
      end
    end)
  end

  defp check_exceptions(_other, _wts), do: {:error, :exception_invalid}

  defp check_exception(%{"excluded" => true} = m) when map_size(m) == 1, do: {:ok, m}

  defp check_exception(%{"period_value" => v, "period_unit" => u} = m) when map_size(m) == 2 do
    case check_period(v, u) do
      {:ok, v, u} -> {:ok, %{"period_value" => v, "period_unit" => u}}
      :error -> :error
    end
  end

  defp check_exception(_other), do: :error

  defp replay?(_prefix, nil), do: false

  defp replay?(prefix, key),
    do:
      Repo.exists?(from(i in IdempotencyRecord, where: i.idempotency_key == ^key), prefix: prefix)

  defp code_free(prefix, code, except_id) do
    taken =
      Repo.exists?(
        from(l in Latest,
          where:
            l.entity_type == @class_type and not l.deleted and
              fragment("?->>'code' = ?", l.field_values, ^code) and
              l.record_id != ^(except_id || Ecto.UUID.generate())
        ),
        prefix: prefix
      )

    if taken, do: {:error, :class_code_taken}, else: :ok
  end

  # --- lookups ----------------------------------------------------------------------------------

  defp find_card(prefix, id) do
    case ReadApi.lookup(prefix, id, ["assets_card"]) do
      {:ok, card} -> {:ok, card}
      {:error, :not_found} -> {:error, :asset_card_not_found}
    end
  end

  defp find_card_or_not_found(prefix, id) do
    case ReadApi.lookup(prefix, id, ["assets_card"]) do
      {:ok, card} -> {:ok, card}
      {:error, :not_found} -> {:error, :not_found}
    end
  end

  defp find_class(prefix, id) do
    case fetch(prefix, @class_type, id) do
      {:ok, row} -> {:ok, row}
      {:error, :not_found} -> {:error, :class_not_found}
    end
  end

  defp find_link(prefix, card_record_id) do
    {:ok,
     Repo.one(
       from(l in Latest,
         where:
           l.entity_type == @link_type and not l.deleted and
             fragment("?->>'asset_card_id' = ?", l.field_values, ^card_record_id)
       ),
       prefix: prefix
     )}
  rescue
    # A tenant that has not upgraded has no table for the type.
    _ -> {:ok, nil}
  end

  defp card_count(prefix, class_id) do
    Repo.aggregate(
      from(l in Latest,
        where:
          l.entity_type == @link_type and not l.deleted and
            fragment("?->>'class_id' = ?", l.field_values, ^class_id)
      ),
      :count,
      prefix: prefix
    )
  end

  defp fetch(prefix, type, id) do
    with {:ok, record_id} <- Ecto.UUID.cast(id),
         %Latest{} = row <-
           Repo.one(
             from(l in Latest,
               where: l.entity_type == ^type and l.record_id == ^record_id and not l.deleted
             ),
             prefix: prefix
           ) do
      {:ok, row}
    else
      _ -> {:error, :not_found}
    end
  end

  defp today(prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, tenant} <- Identity.get_tenant(tenant_id),
         {:ok, date} <- TenantTimezone.today(TenantTimezone.of(tenant)) do
      date
    else
      _ -> Date.utc_today()
    end
  end

  # --- storage ----------------------------------------------------------------------------------

  defp write(kind, prefix, type, record_id, fv, actor, key) do
    attrs =
      %{
        entity_type: type,
        field_values: fv,
        actor_id: actor,
        idempotency_key: key || Ecto.UUID.generate()
      }
      |> then(&if(record_id, do: Map.put(&1, :record_id, record_id), else: &1))

    # scope-all: SEC-518-R1 (maintenance module, own-record system path; the caller is checked tenant-wide by Maintenance.Access)
    result =
      case kind do
        :create -> Records.create_record(attrs, prefix, owner())
        :update -> Records.update_record(attrs, prefix, owner())
      end

    case result do
      {:ok, %{record: record}} ->
        {:ok, record.record_id}

      {:error, {:record_payload_invalid, _}} when type == @class_type ->
        {:error, :class_code_taken}

      {:error, {:record_payload_invalid, _}} ->
        {:error, :card_has_class}

      {:error, {:definition_not_found, _}} ->
        {:error, :definition_not_active}

      {:error, :definition_not_found} ->
        {:error, :definition_not_active}

      {:error, _} = error ->
        error
    end
  end

  defp owner, do: ManagedTypes.owner_for!(Letflow.Modules.Maintenance)

  defp audit(prefix, actor, action, type, record_id, before_row, after_row) do
    entry = %{
      actor_id: actor,
      action: action,
      resource_type: type,
      resource_id: record_id,
      before_state: before_row && audited(before_row),
      after_state: audited(after_row)
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  rescue
    _ -> {:error, :audit_failed}
  end

  # Codes, ids and keys only: no checklist text in the audit entry.
  defp audited(%Latest{field_values: fv}) do
    fv
    |> Map.take(~w(code active asset_card_id class_id exceptions))
    |> then(fn m ->
      case fv["work_types"] do
        list when is_list(list) ->
          Map.put(
            m,
            "work_types",
            Enum.map(list, &Map.take(&1, ~w(key period_value period_unit)))
          )

        _ ->
          m
      end
    end)
  end

  defp class_view(%Latest{field_values: fv} = row, card_count) do
    base = %{
      "id" => row.record_id,
      "code" => fv["code"],
      "name" => fv["name"],
      "active" => fv["active"],
      "plan_status" => Map.get(fv, "plan_status", "active"),
      "plan_resumed_on" => fv["plan_resumed_on"],
      "work_types" => fv["work_types"],
      "created_at" => DateTime.to_iso8601(row.inserted_at)
    }

    if card_count, do: Map.put(base, "card_count", card_count), else: base
  end
end

defmodule Letflow.Modules.Maintenance.Meters do
  @moduledoc """
  M-8 (REQ-923, BP-MAINTENANCE-28, owner D-269): the meters of an item (hours, km, cycles) and the
  readings a technician enters by hand. Two module-managed entity types, `maintenance_meter` and
  `maintenance_meter_reading`, written only here through `Letflow.Entities.Records` with the module
  authority. A reading is append-only: it is never edited or deleted, a correction is a new flagged
  reading with a note.

  ## Rules of a reading

  `value` is an integer `0..999_999_999_999` or a decimal string with at most 3 decimals (JSON floats
  are refused); the stored text is canonical. `read_at` defaults to now, may not be later than now plus
  five minutes and may not be earlier than the last reading's. A value below the last is refused
  (`:value_below_last`, equal is allowed) unless the entry is a correction, which needs a note and
  becomes the new last value. The last value is derived from the readings (greatest `read_at`, then
  entry order), never stored on the meter, so one entry is one write. Entries on one meter are
  serialised by a transaction-scoped advisory lock with a bound key (REQ-045: Postgres arbitrates, no
  process per meter, INV-7).

  A retried idempotency key is answered before the lock with the original reading (matched on the
  stored record, because `read_at` and the last value move), so a retried 201 never turns into a 422;
  the same key with another body is `:idempotency_key_reuse`.

  The tenant is `prefix`, from the token (INV-1). An unknown, malformed or other tenant's id is
  `:not_found` (one body, INV-5).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.Entities.ImportRow
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.EventStore.IdempotencyRecord
  alias Letflow.Identity.User
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @meter_type "maintenance_meter"
  @reading_type "maintenance_meter_reading"
  @code_re ~r/\A[A-Za-z0-9_.-]{1,32}\z/
  @unit_re ~r/\A[\p{L}\p{N}_.%\/-]{1,16}\z/u
  @value_re ~r/\A\d{1,12}(\.\d{1,3})?\z/
  @max_value 999_999_999_999
  @max_name 200
  @max_note 500
  @max_meters 20
  @future_slack 300
  @default_limit 50
  @max_limit 200

  # --- meters -----------------------------------------------------------------------------------

  @doc "Sets up a meter on an active card: `asset_card_id`, `code`, `unit`, optional `name`."
  @spec create(String.t(), map(), map()) :: {:ok, map()} | {:error, term()}
  def create(prefix, attrs, opts) when is_binary(prefix) and is_map(attrs) and is_map(opts) do
    actor = Map.fetch!(opts, :actor_id)
    key = opts[:idempotency_key]

    with :ok <- only_keys(attrs, ~w(asset_card_id code unit name)),
         {:ok, code} <- check_code(attrs["code"]),
         {:ok, unit} <- check_unit(attrs["unit"]),
         {:ok, name} <- check_name(Map.get(attrs, "name")),
         replay? = replay?(prefix, key),
         {:ok, card} <- find_card(prefix, attrs["asset_card_id"]),
         :ok <- if(replay?, do: :ok, else: check_card_active(card)),
         :ok <- if(replay?, do: :ok, else: check_room(prefix, card["record_id"], code)) do
      fv =
        %{
          "asset_card_id" => card["record_id"],
          "code" => code,
          "unit" => unit,
          "active" => true
        }
        |> then(&if(name, do: Map.put(&1, "name", name), else: &1))

      with {:ok, id} <- write(prefix, @meter_type, fv, actor, key, :meter_code_taken),
           {:ok, row} <- fetch(prefix, @meter_type, id),
           :ok <-
             if(replay?,
               do: :ok,
               else:
                 audit(
                   prefix,
                   actor,
                   "maintenance_meter.created",
                   @meter_type,
                   id,
                   meter_audit(row)
                 )
             ) do
        {:ok, meter_view(row, nil, nil)}
      end
    end
  end

  @doc "The meters of a card with the last reading of each, sorted by code."
  @spec list_for_card(String.t(), term()) :: {:ok, map()} | {:error, :not_found}
  def list_for_card(prefix, card_id) when is_binary(prefix) do
    with {:ok, card} <- ReadApi.lookup(prefix, card_id, ["assets_card"]) do
      meters = meters_of(prefix, card["record_id"])
      lasts = Map.new(meters, fn m -> {m.record_id, last_reading(prefix, m.record_id)} end)

      names =
        user_names(prefix, lasts |> Map.values() |> Enum.reject(&is_nil/1) |> Enum.map(&reader/1))

      {:ok,
       %{
         "card" => %{
           "id" => card["record_id"],
           "inventory_number" => card["inventory_number"],
           "name" => card["name"]
         },
         "meters" =>
           Enum.map(meters, fn m ->
             last = lasts[m.record_id]
             meter_view(m, last, last && Map.get(names, reader(last)))
           end)
       }}
    end
  end

  # --- readings ---------------------------------------------------------------------------------

  @doc "Enters one reading on a meter (`value`, `read_at`, `note`, `correction`)."
  @spec enter_reading(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def enter_reading(prefix, meter_id, attrs, opts) when is_binary(prefix) and is_map(attrs) do
    actor = Map.fetch!(opts, :actor_id)
    key = Map.fetch!(opts, :idempotency_key)

    with :ok <- only_keys(attrs, ~w(value read_at note correction)),
         {:ok, value} <- check_value(attrs["value"]),
         {:ok, read_at} <- check_read_at(Map.get(attrs, "read_at")),
         {:ok, note} <- check_note(Map.get(attrs, "note")),
         {:ok, correction} <- check_correction(Map.get(attrs, "correction", false)),
         :ok <- if(correction and is_nil(note), do: {:error, :note_required}, else: :ok) do
      body = %{value: value, read_at: read_at, note: note, correction: correction}

      if replay?(prefix, key) do
        replay(prefix, meter_id, attrs, body, actor, key)
      else
        with {:ok, meter} <- fetch(prefix, @meter_type, meter_id) do
          locked_write(prefix, meter, body, actor, key)
        end
      end
    end
  end

  @doc "The readings of a meter, newest first. `params`: `limit`, `cursor`."
  @spec readings(String.t(), term(), map()) :: {:ok, map()} | {:error, term()}
  def readings(prefix, meter_id, params) when is_binary(prefix) and is_map(params) do
    with {:ok, meter} <- fetch(prefix, @meter_type, meter_id),
         :ok <-
           if(Enum.all?(Map.keys(params), &(&1 in ~w(limit cursor))),
             do: :ok,
             else: {:error, :invalid_filter}
           ),
         {:ok, limit} <- limit_param(params),
         {:ok, cursor} <- cursor_param(params) do
      id = meter.record_id

      rows =
        from(l in Latest,
          where:
            l.entity_type == @reading_type and l.deleted == false and
              fragment("?->>'meter_id' = ?", l.field_values, ^id),
          order_by: [
            desc: fragment("?->>'read_at'", l.field_values),
            desc: l.record_id
          ],
          limit: ^(limit + 1)
        )
        |> where_cursor(cursor)
        |> Repo.all(prefix: prefix)

      {page, rest} = Enum.split(rows, limit)
      names = user_names(prefix, Enum.map(page, &reader/1))

      next =
        if rest == [] do
          nil
        else
          last = List.last(page)
          Base.url_encode64(last.field_values["read_at"] <> "|" <> last.record_id, padding: false)
        end

      {:ok,
       %{rows: Enum.map(page, &reading_view(&1, Map.get(names, reader(&1)))), next_cursor: next}}
    end
  end

  defp where_cursor(q, nil), do: q

  defp where_cursor(q, {read_at, rid}) do
    from(l in q,
      where:
        fragment("?->>'read_at' < ?", l.field_values, ^read_at) or
          (fragment("?->>'read_at' = ?", l.field_values, ^read_at) and
             l.record_id < type(^rid, Ecto.UUID))
    )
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
    with {:ok, text} when is_binary(text) and byte_size(text) <= 120 <-
           Map.fetch(params, "cursor"),
         {:ok, raw} <- Base.url_decode64(text, padding: false),
         [read_at, rid] <- String.split(raw, "|"),
         {:ok, rid} <- Ecto.UUID.cast(rid),
         true <- String.valid?(read_at) and byte_size(read_at) <= 40,
         false <- String.contains?(read_at, <<0>>) do
      {:ok, {read_at, rid}}
    else
      :error -> {:ok, nil}
      _ -> {:error, :invalid_filter}
    end
  end

  # --- the write path of a reading ---------------------------------------------------------------

  defp locked_write(prefix, meter, body, actor, key) do
    id = meter.record_id

    Repo.transaction(fn ->
      # Postgres arbitrates (REQ-045): one entry at a time per meter; the key is a bound parameter.
      Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
        prefix <> ":maintenance_meter:" <> id
      ])

      last = last_reading(prefix, id)

      with :ok <- check_against_last(body, last),
           fv = reading_fields(id, body, actor, last),
           {:ok, rid} <- write(prefix, @reading_type, fv, actor, key, :record_payload_invalid),
           {:ok, row} <- fetch(prefix, @reading_type, rid),
           action =
             if(body.correction,
               do: "maintenance_meter.reading_corrected",
               else: "maintenance_meter.reading_entered"
             ),
           :ok <- audit(prefix, actor, action, @reading_type, rid, reading_audit(row)) do
        reading_view(row, nil)
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
    |> case do
      {:ok, view} -> {:ok, with_name(prefix, view)}
      {:error, _} = error -> error
    end
  end

  defp with_name(prefix, view) do
    name = prefix |> user_names([view["read_by"]]) |> Map.get(view["read_by"])
    Map.put(view, "read_by_name", name)
  end

  defp reading_fields(meter_id, body, actor, last) do
    %{
      "meter_id" => meter_id,
      "value" => body.value,
      "read_at" => DateTime.to_iso8601(body.read_at),
      "read_by" => actor,
      "correction" => body.correction,
      "previous_value" => last && last.field_values["value"]
    }
    |> then(&if(body.note, do: Map.put(&1, "note", body.note), else: &1))
    |> Map.reject(fn {_k, v} -> is_nil(v) end)
  end

  defp check_against_last(_body, nil), do: :ok

  defp check_against_last(body, last) do
    {:ok, last_at, _} = DateTime.from_iso8601(last.field_values["read_at"])

    cond do
      DateTime.compare(body.read_at, last_at) == :lt ->
        {:error, :read_at_before_last}

      not body.correction and
          Decimal.compare(Decimal.new(body.value), Decimal.new(last.field_values["value"])) == :lt ->
        {:error, :value_below_last}

      true ->
        :ok
    end
  end

  # A claimed key goes to Records alone and answers the original; the stored record is compared with
  # the body, because read_at and the last value move between the first call and the retry.
  defp replay(prefix, meter_id, attrs, body, actor, key) do
    fv = %{
      "meter_id" => meter_id,
      "value" => body.value,
      "read_at" => DateTime.to_iso8601(body.read_at),
      "read_by" => actor,
      "correction" => body.correction
    }

    # scope-all: SEC-518-R1 (maintenance module, own-record system path; the caller is checked tenant-wide by Maintenance.Access)
    result =
      Records.create_record(
        %{
          entity_type: @reading_type,
          field_values: fv,
          actor_id: actor,
          idempotency_key: key,
          idempotency_match: :target
        },
        prefix,
        owner()
      )

    with {:ok, %{record: record}} <- result,
         {:ok, row} <- fetch(prefix, @reading_type, record.record_id),
         :ok <- same_request(row.field_values, meter_id, attrs, body) do
      {:ok, with_name(prefix, reading_view(row, nil))}
    else
      {:error, {:definition_not_found, _}} -> {:error, :definition_not_active}
      {:error, :definition_not_found} -> {:error, :definition_not_active}
      {:error, :not_found} -> {:error, :idempotency_key_reuse}
      {:error, _} = error -> error
    end
  end

  defp same_request(stored, meter_id, attrs, body) do
    same? =
      stored["meter_id"] == meter_id and stored["value"] == body.value and
        stored["correction"] == body.correction and stored["note"] == body.note and
        (not Map.has_key?(attrs, "read_at") or
           stored["read_at"] == DateTime.to_iso8601(body.read_at))

    if same?, do: :ok, else: {:error, :idempotency_key_reuse}
  end

  # --- checks -----------------------------------------------------------------------------------

  defp only_keys(attrs, allowed) do
    case Enum.find(Map.keys(attrs), &(&1 not in allowed and not ImportRow.extension_key?(&1))) do
      nil -> :ok
      key -> {:error, {:field_not_allowed, to_string(key)}}
    end
  end

  defp check_code(code) when is_binary(code) and byte_size(code) <= 32 do
    if Regex.match?(@code_re, code), do: {:ok, code}, else: {:error, :meter_code_invalid}
  end

  defp check_code(_other), do: {:error, :meter_code_invalid}

  defp check_unit(unit) when is_binary(unit) and byte_size(unit) <= 64 do
    if String.valid?(unit) and Regex.match?(@unit_re, unit),
      do: {:ok, unit},
      else: {:error, :unit_invalid}
  end

  defp check_unit(_other), do: {:error, :unit_invalid}

  defp check_name(nil), do: {:ok, nil}

  defp check_name(text) when is_binary(text) do
    cond do
      byte_size(text) > @max_name * 4 + 64 -> {:error, {:field_invalid, "name"}}
      not String.valid?(text) -> {:error, {:field_invalid, "name"}}
      String.length(String.trim(text)) > @max_name -> {:error, {:field_invalid, "name"}}
      String.trim(text) == "" -> {:ok, nil}
      true -> {:ok, String.trim(text)}
    end
  end

  defp check_name(_other), do: {:error, {:field_invalid, "name"}}

  # Byte bound first (SF-01), then the format; the stored text is canonical.
  defp check_value(v) when is_integer(v) and v >= 0 and v <= @max_value,
    do: {:ok, Integer.to_string(v)}

  defp check_value(v) when is_binary(v) and byte_size(v) <= 16 do
    if Regex.match?(@value_re, v),
      do: {:ok, v |> Decimal.new() |> Decimal.normalize() |> Decimal.to_string(:normal)},
      else: {:error, :value_invalid}
  end

  defp check_value(_other), do: {:error, :value_invalid}

  defp check_read_at(nil), do: {:ok, DateTime.truncate(DateTime.utc_now(), :second)}

  defp check_read_at(text) when is_binary(text) and byte_size(text) <= 40 do
    case DateTime.from_iso8601(text) do
      {:ok, dt, _offset} ->
        dt = dt |> DateTime.shift_zone!("Etc/UTC") |> DateTime.truncate(:second)

        if DateTime.diff(dt, DateTime.utc_now()) > @future_slack,
          do: {:error, :read_at_in_future},
          else: {:ok, dt}

      _ ->
        {:error, :read_at_invalid}
    end
  end

  defp check_read_at(_other), do: {:error, :read_at_invalid}

  defp check_note(nil), do: {:ok, nil}

  defp check_note(text) when is_binary(text) do
    cond do
      byte_size(text) > @max_note -> {:error, :note_too_long}
      not String.valid?(text) -> {:error, {:field_invalid, "note"}}
      String.trim(text) == "" -> {:ok, nil}
      true -> {:ok, String.trim(text)}
    end
  end

  defp check_note(_other), do: {:error, {:field_invalid, "note"}}

  defp check_correction(v) when is_boolean(v), do: {:ok, v}
  defp check_correction(_other), do: {:error, {:field_invalid, "correction"}}

  defp check_card_active(%{"active" => true}), do: :ok
  defp check_card_active(_card), do: {:error, :asset_card_inactive}

  defp check_room(prefix, card_record_id, code) do
    meters = meters_of(prefix, card_record_id)

    cond do
      Enum.any?(meters, &(&1.field_values["code"] == code)) -> {:error, :meter_code_taken}
      length(meters) >= @max_meters -> {:error, :meter_limit_reached}
      true -> :ok
    end
  rescue
    # A tenant that has not upgraded has no table for the type.
    _ -> :ok
  end

  defp replay?(_prefix, nil), do: false

  defp replay?(prefix, key),
    do:
      Repo.exists?(from(i in IdempotencyRecord, where: i.idempotency_key == ^key), prefix: prefix)

  # --- lookups ----------------------------------------------------------------------------------

  defp find_card(prefix, id) do
    case ReadApi.lookup(prefix, id, ["assets_card"]) do
      {:ok, card} -> {:ok, card}
      {:error, :not_found} -> {:error, :asset_card_not_found}
    end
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
  rescue
    # A tenant that has not upgraded has no table for the type.
    _ -> {:error, :not_found}
  end

  defp meters_of(prefix, card_record_id) do
    from(l in Latest,
      where:
        l.entity_type == @meter_type and not l.deleted and
          fragment("?->>'asset_card_id' = ?", l.field_values, ^card_record_id),
      order_by: [asc: fragment("?->>'code'", l.field_values)]
    )
    |> Repo.all(prefix: prefix)
  rescue
    _ -> []
  end

  defp last_reading(prefix, meter_id) do
    from(l in Latest,
      where:
        l.entity_type == @reading_type and not l.deleted and
          fragment("?->>'meter_id' = ?", l.field_values, ^meter_id),
      order_by: [desc: fragment("?->>'read_at'", l.field_values), desc: l.inserted_at],
      limit: 1
    )
    |> Repo.one(prefix: prefix)
  rescue
    _ -> nil
  end

  defp reader(%Latest{field_values: fv}), do: fv["read_by"]

  defp user_names(prefix, ids) do
    uuids = ids |> Enum.uniq() |> Enum.flat_map(&cast_uuid/1)

    if uuids == [] do
      %{}
    else
      from(u in User, where: u.id in ^uuids, select: {u.id, u.display_name, u.username})
      |> Repo.all(prefix: prefix)
      |> Map.new(fn {id, display, username} -> {id, label(display, username)} end)
    end
  end

  defp cast_uuid(id) when is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> [uuid]
      :error -> []
    end
  end

  defp cast_uuid(_other), do: []

  defp label(display, username) do
    cond do
      is_binary(display) and String.trim(display) != "" -> String.trim(display)
      is_binary(username) and String.trim(username) != "" -> String.trim(username)
      true -> nil
    end
  end

  # --- storage ----------------------------------------------------------------------------------

  defp write(prefix, type, fv, actor, key, payload_invalid_as) do
    attrs = %{
      entity_type: type,
      field_values: fv,
      actor_id: actor,
      idempotency_key: key || Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (maintenance module, own-record system path; the caller is checked tenant-wide by Maintenance.Access)
    case Records.create_record(attrs, prefix, owner()) do
      {:ok, %{record: record}} ->
        {:ok, record.record_id}

      {:error, {:record_payload_invalid, _} = reason} ->
        if payload_invalid_as == :record_payload_invalid,
          do: {:error, reason},
          else: {:error, payload_invalid_as}

      {:error, {:definition_not_found, _}} ->
        {:error, :definition_not_active}

      {:error, :definition_not_found} ->
        {:error, :definition_not_active}

      {:error, _} = error ->
        error
    end
  end

  defp owner, do: ManagedTypes.owner_for!(Letflow.Modules.Maintenance)

  defp audit(prefix, actor, action, type, record_id, after_state) do
    entry = %{
      actor_id: actor,
      action: action,
      resource_type: type,
      resource_id: record_id,
      before_state: nil,
      after_state: after_state
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  rescue
    _ -> {:error, :audit_failed}
  end

  # Codes, ids and values only: no note text in the audit entry.
  defp meter_audit(%Latest{field_values: fv}),
    do: Map.take(fv, ~w(asset_card_id code unit active))

  defp reading_audit(%Latest{field_values: fv}),
    do: Map.take(fv, ~w(meter_id value read_at correction previous_value))

  # --- views ------------------------------------------------------------------------------------

  defp meter_view(%Latest{field_values: fv} = row, last, last_name) do
    %{
      "id" => row.record_id,
      "asset_card_id" => fv["asset_card_id"],
      "code" => fv["code"],
      "name" => fv["name"],
      "unit" => fv["unit"],
      "active" => fv["active"],
      "created_at" => DateTime.to_iso8601(row.inserted_at),
      "last" =>
        last &&
          %{
            "value" => last.field_values["value"],
            "read_at" => last.field_values["read_at"],
            "read_by" => last.field_values["read_by"],
            "read_by_name" => last_name,
            "correction" => last.field_values["correction"]
          }
    }
  end

  defp reading_view(%Latest{field_values: fv} = row, name) do
    %{
      "id" => row.record_id,
      "meter_id" => fv["meter_id"],
      "value" => fv["value"],
      "read_at" => fv["read_at"],
      "read_by" => fv["read_by"],
      "read_by_name" => name,
      "note" => fv["note"],
      "correction" => fv["correction"],
      "previous_value" => fv["previous_value"],
      "created_at" => DateTime.to_iso8601(row.inserted_at)
    }
  end
end

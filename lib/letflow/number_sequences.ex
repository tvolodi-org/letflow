defmodule Letflow.NumberSequences do
  @moduledoc """
  Tenant-scoped number sequences bound to a record type (REQ-541, GH #3160).

  A definition (`create_definition/2`) gives one entity type a human number such as
  `ORD-2026-000042` (`<prefix>-<year>-<n padded>`) or `ORD-000042` (period `none`). The records
  pipeline (`Letflow.Entities.Records`) numbers a record of a bound type inside its create
  transaction, on every create path.

  ## Audited create

  `create_definition/2` is the unaudited, code-only writer; `create_definition_audited/3` is the
  one for routes: it writes the definition and its audit entry in one transaction.
  `list_definitions/1` reads the definitions for the list route.

  ## Not the document allocator

  This is a new, small allocator. It follows the gap-free protocol of decision 0056 D2
  (insert-if-absent of the counter row, `SELECT ... FOR UPDATE`, then the increment, all in the
  caller's transaction) on its own tables. It neither reads nor writes the document sequence table and
  does not touch `lib/letflow/documents/`.

  ## Where the number lives

  Not in the record's field values, the event payload or `entity_record_latest`: it is a row of
  `number_sequence_numbers` keyed by (entity type, record id), so no create or update payload can
  supply or change it. The create result carries it in the virtual field
  `Letflow.Entities.Record.Latest.record_number`; `number_for/3` and `numbers_for/3` read it.

  ## Period and zone

  `period_for/3` is the one place where the year boundary is computed: the year of the server
  clock instant (`now/0`; tests inject a clock through `:number_sequences_clock`) on a wall clock
  in the TENANT zone (`Letflow.Identity.TenantTimezone`, default Asia/Almaty; PostgreSQL decides
  the offset, BP-PLATFORM-33), not UTC. Changing a tenant's zone renumbers nothing already issued. The first number after a year change is 1 (a new counter row); the previous year's
  row is not touched.

  A caller may name the period of its own record (T-5689): the year of the record's own date, so
  a record dated in December and approved in January takes its number from the sequence of its own
  year and the year of the number and the year of the record never differ. The key is checked
  against the definition of the sequence (`period_of/2`): a year series takes a four digit year, a
  series without a period takes `"none"`.

  ## Lock position (decision 0061)

  The counter row is item 5a of the lock order: it is only ever locked while the sequence row of
  its entity type (item 5) is held, and before the audit chain row (item 6). `lock_counter/3`
  takes it right after the type's sequence row in the type-lock step; `allocate/6` then increments
  the row that is already held. The step writes an empty counter row at most (insert-if-absent),
  no event, audit row or sequence number.

  ## Cancel: return or gap (T-4215, BP-PLATFORM-32)

  `cancel_number/4` is the one writer for a cancelled numbered record. Under the counter's row
  lock: if the record holds the LAST number of its (series, period) the number goes back (the
  allocation row is deleted, the counter lowered by one, the next record takes it again) and a
  `"returned"` line is logged; otherwise the number stays used and a `"gap"` line is logged. Both
  trigger exceptions this needs are opened only by the transaction-local setting
  `letflow.number_return`, set here and nowhere else. A second cancel of the same record is
  refused (`{:error, :already_cancelled}`) and writes nothing. `list_gap_log/2` reads the log.

  ## Tenant scoping (INV-1, INV-6)

  Every Repo call carries the tenant `prefix`; `tenant_id` is derived from it and no function
  accepts a tenant identifier otherwise.
  """

  import Ecto.Changeset
  import Ecto.Query

  require Logger

  alias Ecto.Multi
  alias Letflow.Audit
  alias Letflow.Entities.Definitions
  alias Letflow.Entities.EntityDefinition
  alias Letflow.Identity.TenantTimezone
  alias Letflow.NumberSequences.Counter
  alias Letflow.NumberSequences.Definition
  alias Letflow.NumberSequences.GapLog
  alias Letflow.NumberSequences.Number
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @definition_keys ~w(key entity_type prefix padding period)a
  @optional_keys [:suffix]
  @counter_max 999_999_999_999
  @reason_max_bytes 500

  @type actor :: %{
          required(:user_id) => String.t() | nil,
          optional(:trace_id) => String.t() | nil,
          optional(atom()) => term()
        }

  @type allocation :: %{number: pos_integer(), formatted: String.t(), period: String.t()}

  @doc """
  Creates the definition binding `attrs.entity_type` to a number format.

  `attrs` keys: `key`, `entity_type`, `prefix` (1..8 letters or digits), `padding` (1..12) and
  `period` (`"year"` or `"none"`, atoms accepted). A `tenant_id` key is ignored: the tenant is the
  one of `schema_prefix`. A managed type answers `{:error, :entity_type_managed}`, an append-only
  type `{:error, {:entity_append_only, type}}`, an unknown one
  `{:error, {:entity_type_not_found, type}}`; an invalid or duplicate attribute answers
  `{:error, %Ecto.Changeset{}}`. Nothing is written on an error.

  `opts[:module_id]` (T-4424): a module's own install hook binds a series to a type its OWN pack
  declared managed; the definition is then accepted when `managed_by` equals that module id (a
  type managed by another module, or an unmanaged one named with a module id, is still checked as
  before).
  """
  @spec create_definition(map(), schema_prefix :: String.t(), keyword()) ::
          {:ok, Definition.t()} | {:error, term()}
  def create_definition(attrs, schema_prefix, opts \\ [])
      when is_map(attrs) and is_binary(schema_prefix) and is_list(opts) do
    with {:ok, changeset} <- prepare_definition(attrs, schema_prefix, opts) do
      case Repo.insert(changeset, prefix: schema_prefix) do
        {:ok, definition} -> {:ok, definition}
        {:error, %Ecto.Changeset{} = invalid} -> {:error, invalid}
      end
    end
  end

  @doc """
  `create_definition/2` with an audit entry (action `number_sequence_definition.create`) written
  in the same transaction: the definition and its audit row are stored together or not at all.

  `actor` carries the acting principal as `:user_id` (and an optional `:trace_id`). A refusal
  answers the same shape as `create_definition/2` and writes neither a definition nor an audit
  entry. A failure of the transaction itself (for example an unusable audit table) rolls it back
  and answers `{:error, {:transaction_failed, exception}}`; it does not raise.
  """
  @spec create_definition_audited(map(), actor(), schema_prefix :: String.t()) ::
          {:ok, Definition.t()} | {:error, term()}
  def create_definition_audited(attrs, actor, schema_prefix)
      when is_map(attrs) and is_map(actor) and is_binary(schema_prefix) do
    with {:ok, changeset} <- prepare_definition(attrs, schema_prefix, []) do
      Multi.new()
      |> Multi.insert(:definition, changeset, prefix: schema_prefix)
      |> Multi.merge(fn %{definition: d} ->
        Audit.append_multi(
          Multi.new(),
          :audit,
          %{
            actor_id: Map.get(actor, :user_id),
            action: "number_sequence_definition.create",
            resource_type: "number_sequence_definition",
            resource_id: d.id,
            before_state: nil,
            after_state: %{
              id: d.id,
              key: d.key,
              entity_type: d.entity_type,
              prefix: d.prefix,
              padding: d.padding,
              period: d.period,
              suffix: d.suffix
            },
            trace_id: Map.get(actor, :trace_id)
          },
          schema_prefix
        )
      end)
      |> run_audited(schema_prefix)
    end
  end

  @doc """
  The definitions of the tenant of `schema_prefix`, ordered by key (unique per tenant, so the
  order is total). Read-only; an empty tenant answers `[]`.
  """
  @spec list_definitions(schema_prefix :: String.t()) :: [Definition.t()]
  def list_definitions(schema_prefix) when is_binary(schema_prefix) do
    Repo.all(from(d in Definition, order_by: [asc: d.key]), prefix: schema_prefix)
  end

  # Audit.insert_entry raises on a database failure and Repo.transaction does not convert a
  # raise, so it is rescued here (INV-8); only the exception module is logged (INV-4).
  defp run_audited(multi, schema_prefix) do
    case Repo.transaction(multi, prefix: schema_prefix) do
      {:ok, %{definition: definition}} -> {:ok, definition}
      {:error, :definition, %Ecto.Changeset{} = invalid, _changes} -> {:error, invalid}
      {:error, _step, reason, _changes} -> {:error, {:transaction_failed, reason}}
    end
  rescue
    error ->
      Logger.error("number sequence definition create failed: #{inspect(error.__struct__)}")
      {:error, {:transaction_failed, error}}
  end

  defp prepare_definition(attrs, schema_prefix, opts) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(schema_prefix),
         {:ok, changeset} <- definition_changeset(attrs, tenant_id),
         :ok <-
           check_bindable(
             get_change(changeset, :entity_type),
             schema_prefix,
             Keyword.get(opts, :module_id)
           ) do
      {:ok, changeset}
    end
  end

  defp definition_changeset(attrs, tenant_id) do
    params =
      for key <- @definition_keys,
          value = fetch_attr(attrs, key),
          not is_nil(value),
          into: %{},
          do: {key, normalise(key, value)}

    params = Map.merge(params, suffix_param(attrs))

    changeset =
      %Definition{tenant_id: tenant_id}
      |> cast(params, @definition_keys ++ @optional_keys)
      |> validate_required(@definition_keys)
      |> validate_format(:suffix, ~r/\A[\p{L}\p{N}\/]{1,8}\z/u)
      |> validate_length(:key, min: 1, max: 100)
      |> validate_format(:prefix, ~r/\A[A-Za-z0-9]{1,8}\z/)
      |> validate_number(:padding, greater_than_or_equal_to: 1, less_than_or_equal_to: 12)
      |> validate_inclusion(:period, ["year", "none"])
      |> unique_constraint(:key, name: :number_sequence_definitions_key_index)
      |> unique_constraint(:entity_type, name: :number_sequence_definitions_entity_type_index)

    if changeset.valid?, do: {:ok, changeset}, else: {:error, changeset}
  end

  # An empty suffix means "none"; a non-text value is passed on so the changeset refuses it.
  defp suffix_param(attrs) do
    case fetch_attr(attrs, :suffix) do
      nil -> %{}
      "" -> %{}
      value -> %{suffix: value}
    end
  end

  defp fetch_attr(attrs, key), do: Map.get(attrs, key, Map.get(attrs, Atom.to_string(key)))

  defp normalise(:period, value) when is_atom(value) and not is_nil(value),
    do: Atom.to_string(value)

  defp normalise(_key, value), do: value

  defp check_bindable(entity_type, schema_prefix, module_id) do
    case Definitions.get_active_definition_by_name(entity_type, schema_prefix) do
      {:ok, %EntityDefinition{managed_by: managed_by}}
      when not is_nil(managed_by) and managed_by != module_id ->
        {:error, :entity_type_managed}

      {:ok, %EntityDefinition{definition_json: %{"append_only" => true}}} ->
        {:error, {:entity_append_only, entity_type}}

      {:ok, %EntityDefinition{}} ->
        :ok

      {:error, :not_found} ->
        {:error, {:entity_type_not_found, entity_type}}

      {:error, _reason} = error ->
        error
    end
  end

  @doc "The definition bound to `entity_type`, or `:none` (one indexed read)."
  @spec fetch_binding(String.t(), schema_prefix :: String.t(), module()) ::
          {:ok, Definition.t()} | :none
  def fetch_binding(entity_type, schema_prefix, repo \\ Repo)
      when is_binary(entity_type) and is_binary(schema_prefix) do
    case repo.one(from(d in Definition, where: d.entity_type == ^entity_type),
           prefix: schema_prefix
         ) do
      %Definition{} = definition -> {:ok, definition}
      nil -> :none
    end
  end

  @doc """
  The period key of a definition at the UTC instant `now`: `"none"` for period none, else the
  calendar year of `now` on a wall clock in `zone` (the tenant zone, BP-PLATFORM-33) as text.
  The one named function of the year boundary. An unusable zone falls back to the default zone.
  """
  @spec period_for(Definition.t(), DateTime.t(), String.t()) :: String.t()
  def period_for(%Definition{period: "none"}, %DateTime{}, _zone), do: "none"

  def period_for(%Definition{period: "year"}, %DateTime{} = now, zone) do
    case TenantTimezone.year_at(now, zone) do
      {:ok, year} -> Integer.to_string(year)
      {:error, _} -> default_zone_year(now)
    end
  end

  defp default_zone_year(now) do
    {:ok, year} = TenantTimezone.year_at(now, TenantTimezone.default())
    Integer.to_string(year)
  end

  @doc "`period_for/3` at the server clock, in the zone of the definition's tenant."
  @spec current_period(Definition.t()) :: String.t()
  def current_period(%Definition{period: "none"} = definition),
    do: period_for(definition, now(), TenantTimezone.default())

  def current_period(%Definition{tenant_id: tenant_id} = definition),
    do: period_for(definition, now(), TenantTimezone.of_tenant_id(tenant_id))

  @doc """
  Today's date on a wall clock of the definition's tenant, by the same clock as `current_period/1`,
  so a date taken from here is inside the current period. An unusable zone falls back to the
  default zone.
  """
  @spec current_date(Definition.t()) :: Date.t()
  def current_date(%Definition{tenant_id: tenant_id}) do
    at = now()

    case TenantTimezone.date_at(at, TenantTimezone.of_tenant_id(tenant_id)) do
      {:ok, date} -> date
      {:error, _} -> DateTime.to_date(DateTime.add(at, 5 * 3600, :second))
    end
  end

  # Test-only injectable clock (`:number_sequences_clock`, zero-arity fun returning a DateTime).
  defp now do
    case Application.get_env(:letflow, :number_sequences_clock) do
      fun when is_function(fun, 0) -> fun.()
      _ -> DateTime.utc_now()
    end
  end

  @doc "The formatted number of counter value `n`."
  @spec format(Definition.t(), String.t(), pos_integer()) :: String.t()
  def format(%Definition{prefix: prefix, padding: padding, period: period} = d, period_key, n) do
    padded = n |> Integer.to_string() |> String.pad_leading(padding, "0")

    base =
      case period do
        "year" -> "#{prefix}-#{period_key}-#{padded}"
        "none" -> "#{prefix}-#{padded}"
      end

    # The optional suffix follows the number ("NN-K"), T-4374.
    if d.suffix in [nil, ""], do: base, else: "#{base}-#{d.suffix}"
  end

  @doc """
  Locks the counter row of the bound type's current period (insert-if-absent plus `FOR UPDATE`,
  no increment). Returns `{:ok, {:locked, %{definition_id: id, period: period}}}` for a bound type
  and `{:ok, :unbound}` for any other. The period is computed here once; `allocate/6` takes it
  back through its `:period` option, so a year boundary between the two cannot lock one row and
  increment another. Runs in the caller's transaction, after the type's sequence row.
  """
  @spec lock_counter(module(), String.t(), schema_prefix :: String.t()) ::
          {:ok, {:locked, %{definition_id: String.t(), period: String.t()}}} | {:ok, :unbound}
  def lock_counter(repo, entity_type, schema_prefix) do
    case fetch_binding(entity_type, schema_prefix, repo) do
      :none ->
        {:ok, :unbound}

      {:ok, definition} ->
        period = current_period(definition)
        _counter = lock_row(repo, definition, period, schema_prefix)
        {:ok, {:locked, %{definition_id: definition.id, period: period}}}
    end
  end

  @doc """
  Allocates the next number of `definition` for the record `record_id`. The body of a Multi step:
  it runs inside the caller's transaction and opens none. Options: `:period` (the period
  `lock_counter/3` already locked; default the current one).

  A period the caller names is checked against the definition of the sequence (`period_of/2`): a
  year series takes a four digit year, a series without a period takes `"none"`. Any other key is
  refused (`{:error, :invalid_number_period}`) and no number is written. T-5689: the HR orders
  name the year of the order's own date, so the year of the number and the year of the order
  never differ.

  Protocol (decision 0056 D2): insert-if-absent of the counter row, `FOR UPDATE`, increment by
  one, then the allocation-log row (its unique index is the backstop against a duplicate).
  """
  @spec allocate(
          module(),
          Definition.t(),
          String.t(),
          String.t(),
          schema_prefix :: String.t(),
          keyword()
        ) :: {:ok, allocation()} | {:error, term()}
  def allocate(
        repo,
        %Definition{} = definition,
        entity_type,
        record_id,
        schema_prefix,
        opts \\ []
      ) do
    with {:ok, period} <- period_of(definition, Keyword.get(opts, :period)) do
      _locked = lock_row(repo, definition, period, schema_prefix)

      {1, [number]} =
        repo.update_all(
          from(c in Counter,
            where: c.sequence_id == ^definition.id and c.period == ^period,
            select: c.counter
          ),
          [inc: [counter: 1]],
          prefix: schema_prefix
        )

      formatted = format(definition, period, number)

      changeset =
        %Number{
          tenant_id: definition.tenant_id,
          sequence_id: definition.id,
          period: period,
          number: number,
          entity_type: entity_type,
          record_id: record_id,
          formatted: formatted
        }
        |> change()
        |> unique_constraint(:sequence_id, name: :number_sequence_numbers_seq_period_number_index)

      case repo.insert(changeset, prefix: schema_prefix) do
        {:ok, _row} -> {:ok, %{number: number, formatted: formatted, period: period}}
        {:error, %Ecto.Changeset{}} -> {:error, :number_conflict}
      end
    end
  end

  # The period a number is taken from: the one the caller names, or the current one. The key is
  # checked against the definition of the sequence, so a caller can never take a number out of a
  # period the series does not have.
  defp period_of(%Definition{period: "year"} = definition, nil),
    do: {:ok, current_period(definition)}

  defp period_of(%Definition{period: "year"}, period) when is_binary(period) do
    if Regex.match?(~r/\A\d{4}\z/, period),
      do: {:ok, period},
      else: {:error, :invalid_number_period}
  end

  defp period_of(%Definition{period: "none"}, nil), do: {:ok, "none"}
  defp period_of(%Definition{period: "none"}, "none"), do: {:ok, "none"}
  defp period_of(_definition, _period), do: {:error, :invalid_number_period}

  # Insert-if-absent, then the row lock (decision 0056 D2).
  defp lock_row(repo, %Definition{} = definition, period, schema_prefix) do
    repo.insert(
      %Counter{tenant_id: definition.tenant_id, sequence_id: definition.id, period: period},
      on_conflict: :nothing,
      conflict_target: [:sequence_id, :period],
      prefix: schema_prefix
    )

    repo.one(
      from(c in Counter,
        where: c.sequence_id == ^definition.id and c.period == ^period,
        lock: "FOR UPDATE"
      ),
      prefix: schema_prefix
    )
  end

  @doc "The formatted number of one record, or nil when it has none."
  @spec number_for(String.t(), String.t(), schema_prefix :: String.t()) :: String.t() | nil
  def number_for(entity_type, record_id, schema_prefix)
      when is_binary(entity_type) and is_binary(record_id) and is_binary(schema_prefix) do
    Repo.one(
      from(n in Number,
        where: n.entity_type == ^entity_type and n.record_id == type(^record_id, Ecto.UUID),
        select: n.formatted
      ),
      prefix: schema_prefix
    )
  end

  @doc """
  The plain counter value one record was given, or nil when it has none: the number an official
  form prints (`3`), without the prefix, the period and the series letters the system label
  `number_for/3` answers (`HR-2026-03-К`). The caller pads it and adds the letters of its series
  (the `suffix` of the definition), as the printed orders of the HR module do (T-4428).
  """
  @spec number_value(String.t(), String.t(), schema_prefix :: String.t()) :: pos_integer() | nil
  def number_value(entity_type, record_id, schema_prefix)
      when is_binary(entity_type) and is_binary(record_id) and is_binary(schema_prefix) do
    Repo.one(
      from(n in Number,
        where: n.entity_type == ^entity_type and n.record_id == type(^record_id, Ecto.UUID),
        select: n.number
      ),
      prefix: schema_prefix
    )
  end

  @doc "The formatted numbers of several records of one type, keyed by record id."
  @spec numbers_for(String.t(), [String.t()], schema_prefix :: String.t()) :: %{
          String.t() => String.t()
        }
  def numbers_for(entity_type, record_ids, schema_prefix)
      when is_binary(entity_type) and is_list(record_ids) and is_binary(schema_prefix) do
    Repo.all(
      from(n in Number,
        where:
          n.entity_type == ^entity_type and
            n.record_id in type(^record_ids, {:array, Ecto.UUID}),
        select: {n.record_id, n.formatted}
      ),
      prefix: schema_prefix
    )
    |> Map.new()
  end

  @doc """
  The plain counter values of several records of one type, keyed by record id: the numbers an
  official form prints (`3`), without the prefix, the period and the series letters the system
  label `numbers_for/3` answers. One query for the whole list: the printed register of a series
  reads the numbers of all its rows at once (T-4592).
  """
  @spec numbers_values(String.t(), [String.t()], String.t()) :: %{String.t() => pos_integer()}
  def numbers_values(entity_type, record_ids, schema_prefix)
      when is_binary(entity_type) and is_list(record_ids) and is_binary(schema_prefix) do
    Repo.all(
      from(n in Number,
        where:
          n.entity_type == ^entity_type and
            n.record_id in type(^record_ids, {:array, Ecto.UUID}),
        select: {n.record_id, n.number}
      ),
      prefix: schema_prefix
    )
    |> Map.new()
  end

  @doc """
  Cancels the number of record `record_id` of `entity_type` (see "Cancel: return or gap").
  `actor_id` is the person who cancelled, or nil for a system path. Opens its own transaction
  (nests inside the caller's). Answers `{:ok, %{outcome: "returned" | "gap", number: n,
  formatted: text}}`, `{:ok, :unnumbered}` when the record holds no number, or
  `{:error, :already_cancelled}`.
  """
  @spec cancel_number(String.t(), String.t(), String.t() | nil, schema_prefix :: String.t()) ::
          {:ok, map() | :unnumbered} | {:error, :already_cancelled}
  def cancel_number(entity_type, record_id, actor_id, schema_prefix)
      when is_binary(entity_type) and is_binary(record_id) and is_binary(schema_prefix) do
    {:ok, result} =
      Repo.transaction(
        fn -> do_cancel(entity_type, record_id, actor_id, schema_prefix) end,
        prefix: schema_prefix
      )

    result
  end

  defp do_cancel(entity_type, record_id, actor_id, prefix) do
    row =
      Repo.one(
        from(n in Number,
          where: n.entity_type == ^entity_type and n.record_id == type(^record_id, Ecto.UUID)
        ),
        prefix: prefix
      )

    cond do
      logged?(entity_type, record_id, prefix) ->
        {:error, :already_cancelled}

      is_nil(row) ->
        {:ok, :unnumbered}

      true ->
        definition = Repo.get!(Definition, row.sequence_id, prefix: prefix)
        counter = lock_row(Repo, definition, row.period, prefix)

        # A concurrent cancel of the same record may have committed while this one waited for
        # the counter lock: re-check under the lock, the pre-lock check above cannot see it.
        if logged?(entity_type, record_id, prefix) do
          {:error, :already_cancelled}
        else
          finish_cancel(entity_type, record_id, actor_id, prefix, definition, row, counter)
        end
    end
  end

  defp finish_cancel(entity_type, record_id, actor_id, prefix, definition, row, counter) do
    outcome =
      if counter.counter == row.number do
        {:ok, _} = Repo.query("SELECT set_config('letflow.number_return', 'on', true)")

        Repo.delete_all(
          from(n in Number,
            where: n.entity_type == ^entity_type and n.record_id == type(^record_id, Ecto.UUID)
          ),
          prefix: prefix
        )

        Repo.update_all(
          from(c in Counter,
            where: c.sequence_id == ^definition.id and c.period == ^row.period
          ),
          [inc: [counter: -1]],
          prefix: prefix
        )

        {:ok, _} = Repo.query("SELECT set_config('letflow.number_return', 'off', true)")
        "returned"
      else
        "gap"
      end

    Repo.insert!(
      %GapLog{
        id: Ecto.UUID.generate(),
        tenant_id: definition.tenant_id,
        sequence_id: definition.id,
        period: row.period,
        number: row.number,
        formatted: row.formatted,
        entity_type: entity_type,
        record_id: record_id,
        outcome: outcome,
        actor_id: actor_id,
        inserted_at: DateTime.utc_now()
      },
      prefix: prefix
    )

    {:ok, %{outcome: outcome, number: row.number, formatted: row.formatted}}
  end

  defp logged?(entity_type, record_id, prefix) do
    Repo.exists?(
      from(g in GapLog,
        where: g.entity_type == ^entity_type and g.record_id == type(^record_id, Ecto.UUID)
      ),
      prefix: prefix
    )
  end

  @doc """
  The gap-log lines of the tenant, oldest first. Option `:record_ids` narrows the read to those
  records. Read-only; the route and its permission are the next slice.
  """
  @spec list_gap_log(schema_prefix :: String.t(), keyword()) :: [%GapLog{}]
  def list_gap_log(schema_prefix, opts \\ []) when is_binary(schema_prefix) do
    base = from(g in GapLog, order_by: [asc: g.inserted_at, asc: g.number])

    query =
      case Keyword.get(opts, :record_ids) do
        ids when is_list(ids) ->
          from(g in base, where: g.record_id in type(^ids, {:array, Ecto.UUID}))

        _ ->
          base
      end

    Repo.all(query, prefix: schema_prefix)
  end

  @doc """
  The last used number of every series for its current period, keyed by definition id (0 when no
  number was issued yet). Read-only; feeds the counter edit screen.
  """
  @spec current_counters([Definition.t()], schema_prefix :: String.t()) :: %{
          String.t() => integer()
        }
  def current_counters(definitions, schema_prefix) when is_list(definitions) do
    for d <- definitions, into: %{} do
      period = current_period(d)

      value =
        Repo.one(
          from(c in Counter,
            where: c.sequence_id == ^d.id and c.period == ^period,
            select: c.counter
          ),
          prefix: schema_prefix
        )

      {d.id, value || 0}
    end
  end

  @doc """
  Sets the counter (the last used number) of the series `key` for its current period, with an
  audit line (action `number_sequence_counter.edit`: who, series, old value, new value, reason)
  written in the same transaction (T-4374, D-262 item 4: the officer edits the personnel counter).

  `value` must be an integer 0..#{@counter_max}, `reason` a non-blank text of at most
  #{@reason_max_bytes} bytes. A value below the highest number already issued in that period is
  refused (`{:error, :below_issued}`) so a number is never issued twice. Answers
  `{:ok, %{key:, period:, old:, new:}}`, `{:error, :not_found}`, `{:error, :invalid_value}`,
  `{:error, :invalid_reason}`, `{:error, :below_issued}` or `{:error, {:transaction_failed, e}}`.
  A refusal writes nothing.
  """
  @spec set_counter(String.t(), term(), term(), actor(), schema_prefix :: String.t()) ::
          {:ok, map()} | {:error, term()}
  def set_counter(key, value, reason, actor, schema_prefix)
      when is_binary(key) and is_map(actor) and is_binary(schema_prefix) do
    with :ok <- check_counter_value(value),
         {:ok, reason} <- check_reason(reason) do
      run_counter_edit(key, value, reason, actor, schema_prefix)
    end
  end

  defp check_counter_value(v) when is_integer(v) and v >= 0 and v <= @counter_max, do: :ok
  defp check_counter_value(_), do: {:error, :invalid_value}

  # Byte bound first (SF-01), then the content check.
  defp check_reason(reason) when is_binary(reason) and byte_size(reason) <= @reason_max_bytes do
    trimmed = String.trim(reason)

    if String.valid?(trimmed) and trimmed != "" and not String.contains?(trimmed, <<0>>),
      do: {:ok, trimmed},
      else: {:error, :invalid_reason}
  end

  defp check_reason(_), do: {:error, :invalid_reason}

  defp run_counter_edit(key, value, reason, actor, prefix) do
    Multi.new()
    |> Multi.run(:edit, fn _repo, _ -> do_set_counter(key, value, prefix) end)
    |> Multi.merge(fn %{edit: edit} ->
      Audit.append_multi(
        Multi.new(),
        :audit,
        %{
          actor_id: Map.get(actor, :user_id),
          action: "number_sequence_counter.edit",
          resource_type: "number_sequence_definition",
          resource_id: edit.sequence_id,
          before_state: %{series: edit.key, period: edit.period, counter: edit.old},
          after_state: %{series: edit.key, period: edit.period, counter: edit.new, reason: reason},
          trace_id: Map.get(actor, :trace_id)
        },
        prefix
      )
    end)
    |> then(&Repo.transaction(&1, prefix: prefix))
    |> case do
      {:ok, %{edit: edit}} -> {:ok, Map.take(edit, [:key, :period, :old, :new])}
      {:error, :edit, reason, _} -> {:error, reason}
      {:error, _step, reason, _} -> {:error, {:transaction_failed, reason}}
    end
  rescue
    error ->
      Logger.error("number sequence counter edit failed: #{inspect(error.__struct__)}")
      {:error, {:transaction_failed, error}}
  end

  defp do_set_counter(key, value, prefix) do
    case Repo.one(from(d in Definition, where: d.key == ^key), prefix: prefix) do
      nil ->
        {:error, :not_found}

      %Definition{} = definition ->
        period = current_period(definition)
        counter = lock_row(Repo, definition, period, prefix)

        max_issued =
          Repo.one(
            from(n in Number,
              where: n.sequence_id == ^definition.id and n.period == ^period,
              select: max(n.number)
            ),
            prefix: prefix
          ) || 0

        if value < max_issued do
          {:error, :below_issued}
        else
          {:ok, _} = Repo.query("SELECT set_config('letflow.number_edit', 'on', true)")

          Repo.update_all(
            from(c in Counter, where: c.sequence_id == ^definition.id and c.period == ^period),
            [set: [counter: value]],
            prefix: prefix
          )

          {:ok, _} = Repo.query("SELECT set_config('letflow.number_edit', 'off', true)")

          {:ok,
           %{
             sequence_id: definition.id,
             key: definition.key,
             period: period,
             old: counter.counter,
             new: value
           }}
        end
    end
  end
end

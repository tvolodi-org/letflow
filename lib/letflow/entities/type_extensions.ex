defmodule Letflow.Entities.TypeExtensions do
  @moduledoc """
  The only writer of the tenant `x_` extension layer (REQ-609 / GH #3417, decision
  0067-tenant-x, slice I2): `create_extension_audited/3`, `retire_extension_audited/3` and the
  reader `list_extensions/3`. The rows live in `entity_type_extensions` (slice I1); nothing here
  changes how a record is validated or stored (that is slice I3).

  ## The D4 refusals

  1. The type must be extensible by the caller: it has an active definition, it is module-managed
     (`managed_by` set), not append-only, not closed by its module
     (`:non_extensible_entity_types`, REQ-550 slice I6), and the caller is not denied by a type
     restriction.
     Every failure is the one `{:error, :not_found}`, so a caller cannot tell an unknown type from
     one it may not extend (INV-5).
  2. The key is `x_` plus a valid identifier (`Letflow.Entities.Definition.DDL.valid_identifier?/1`).
  3. The key is not a field name of the module definition.
  4. The key is not taken for the type (active or retired).
  5. The spec is one of the six simple types with the allowed keys, is at most
     `max_spec_bytes/0` large and holds only strings PostgreSQL can store (`validate_spec/1`).

  A type name or a spec string with a zero byte or invalid UTF-8 never reaches PostgreSQL
  (INV-8): the name answers `:not_found`, the spec `:invalid_extension_spec`.

  A type holds at most `max_per_type/0` rows; retired rows count, so retiring does not free a
  slot. The cap is counted under a transaction advisory lock keyed by schema and type, so two
  concurrent creators cannot both take the last slot.

  ## Retire, not delete

  `retire_extension_audited/3` sets `status = "retired"`; the row and its name stay (decision D3).
  Retiring a retired row answers the row unchanged and writes no audit entry.

  ## Lock position (decision 0061)

  The advisory lock is taken first and is not part of the numbered row-lock order; no sequence or
  counter row is taken. The retire path locks the extension row, and the audit chain row (item 6)
  is taken last by `Letflow.Audit.append_multi/4`.

  ## Tenant scoping (INV-1, INV-6)

  Every Repo call carries the tenant `prefix`; the tenant id is derived from it by
  `Letflow.TenantProvisioning.tenant_id_for_schema_name/1` and no function accepts one.
  """

  import Ecto.Query

  require Logger

  alias Ecto.Multi
  alias Letflow.Audit
  alias Letflow.Entities.Definition.DDL
  alias Letflow.Entities.Definitions
  alias Letflow.Entities.EntityDefinition
  alias Letflow.Entities.EntityTypeExtension
  alias Letflow.Entities.TypeAccess
  alias Letflow.Modules.Catalog
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @max_per_type 50
  @max_spec_bytes 8_192
  # A byte bound ahead of the string checks; extensible type names are identifiers (63 bytes).
  @max_type_name_bytes 255
  @spec_keys ~w(type required default enum_values min max non_negative)
  @spec_types ~w(string integer boolean date datetime enum)

  # REQ-550 slice I3 (decision 0067 D2): the prefix every tenant `x_` key carries.
  @extension_prefix "x_"

  @type actor :: %{
          required(:user_id) => String.t() | nil,
          optional(:trace_id) => String.t() | nil,
          optional(atom()) => term()
        }

  @doc "The most extensions one entity type can hold, retired ones included."
  @spec max_per_type() :: pos_integer()
  def max_per_type, do: @max_per_type

  @doc """
  The largest spec accepted, enum values included, measured as `:erlang.external_size/1` of the
  submitted term (about the byte length of its strings plus a few bytes per value).
  """
  @spec max_spec_bytes() :: pos_integer()
  def max_spec_bytes, do: @max_spec_bytes

  @doc """
  The `x_` keys of a document, in the order the map holds them. A key of the tenant layer is one
  that starts with the layer's prefix; nothing else is (REQ-550 slice I3, decision 0067 D2).

  A key that is not a binary is not a key of the layer: the documents this reads are caller
  supplied, so an atom key is skipped instead of raising (INV-8).
  """
  @spec extension_keys(map()) :: [String.t()]
  def extension_keys(document) when is_map(document) do
    document
    |> Map.keys()
    |> Enum.filter(&(is_binary(&1) and String.starts_with?(&1, @extension_prefix)))
  end

  @doc """
  The document without its `x_` keys: the module's own part. The module definition refuses unknown
  keys, so the tenant part is never validated with it (REQ-550 slice I3, design section 5.1).
  """
  @spec drop_extension_values(map()) :: map()
  def drop_extension_values(document) when is_map(document),
    do: Map.drop(document, extension_keys(document))

  @doc """
  The `x_` keys of a document with their values: the tenant's part. A module write carries these
  values through untouched (REQ-550 slice I3, design section 5.1).
  """
  @spec extension_values(map()) :: map()
  def extension_values(document) when is_map(document),
    do: Map.take(document, extension_keys(document))

  @doc """
  The defaults of the ACTIVE extension rows of `entity_type`, as a map of name to default value.
  A row without a default contributes nothing; a retired row contributes nothing.

  This is the reader of the layer's own rows for the module write path (REQ-550 slice I3, design
  section 5.1 rule 2): a module create applies the defaults of the active fields, and applies
  nothing else. The values are NOT validated here: a tenant that tightens a field can never stop
  a posting (design section 5.1 rule 3). A default that breaks its OWN bounds is not applied at
  all (a row written before the bound check existed may carry one).

  A type that is not EXTENSIBLE contributes nothing (design section 6.1: a type this slice closes
  loses its `x_` fields from the layer, and the tenant may not manage them any more, so the
  platform must not write their defaults either).
  """
  @spec active_defaults(String.t(), schema_prefix :: String.t()) :: map()
  def active_defaults(entity_type, prefix)
      when is_binary(entity_type) and is_binary(prefix) do
    if extensible_type?(entity_type, prefix) do
      with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix) do
        rows =
          Repo.all(
            from(e in EntityTypeExtension,
              where:
                e.tenant_id == ^tenant_id and e.entity_type == ^entity_type and
                  e.status == "active",
              select: {e.name, e.spec}
            ),
            prefix: prefix
          )

        rows
        |> Enum.flat_map(fn
          {name, spec} when is_map(spec) ->
            case Map.get(spec, "default") do
              nil -> []
              default -> if(default_ok?(spec), do: [{name, default}], else: [])
            end

          _other ->
            []
        end)
        |> Map.new()
      else
        {:error, _reason} -> %{}
      end
    else
      %{}
    end
  end

  @doc """
  Whether the type `entity_type` is extensible AT ALL: it has an active definition, it is
  module-managed, it is not append-only and its module does not close it (the manifest key
  `:non_extensible_entity_types`, REQ-550 slice I6). The caller's own access to the type is a
  separate question (`Letflow.Entities.TypeAccess`); this is the rule the layer itself is built
  on, without a caller.
  """
  @spec extensible_type?(String.t(), schema_prefix :: String.t()) :: boolean()
  def extensible_type?(entity_type, prefix)
      when is_binary(entity_type) and is_binary(prefix) do
    case Definitions.get_active_definition_by_name(entity_type, prefix) do
      {:ok, %EntityDefinition{managed_by: nil}} ->
        false

      {:ok, %EntityDefinition{definition_json: %{"append_only" => true}}} ->
        false

      {:ok, %EntityDefinition{managed_by: module_id}} when is_binary(module_id) ->
        Catalog.extensible?(module_id, entity_type)

      {:ok, %EntityDefinition{}} ->
        true

      {:error, _reason} ->
        false
    end
  end

  @doc """
  Creates an extension of `attrs["entity_type"]` named `attrs["name"]` with `attrs["spec"]` and
  its audit entry in one transaction. Only those three keys are read (string or atom keys).

  Errors: `:not_found`, `{:extension_key_invalid, name}`, `{:extension_key_reserved, name}`,
  `:extension_key_taken`, `:invalid_extension_spec`, `:extension_limit_reached`,
  `{:transaction_failed, reason}`.
  """
  @spec create_extension_audited(map(), actor(), schema_prefix :: String.t()) ::
          {:ok, EntityTypeExtension.t()} | {:error, term()}
  def create_extension_audited(attrs, actor, prefix)
      when is_map(attrs) and is_map(actor) and is_binary(prefix) do
    entity_type = fetch_attr(attrs, :entity_type)
    name = fetch_attr(attrs, :name)
    spec = fetch_attr(attrs, :spec)

    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, definition} <- check_extensible(entity_type, Map.get(actor, :user_id), prefix),
         :ok <- check_key(entity_type, name),
         :ok <- check_reserved(definition, name),
         :ok <- check_not_taken(tenant_id, entity_type, name, prefix),
         {:ok, spec} <- validate_spec(spec) do
      attrs = %{tenant_id: tenant_id, entity_type: entity_type, name: name, spec: spec}

      Multi.new()
      |> Multi.run(:lock, fn _repo, _changes ->
        lock_type!(prefix, entity_type)
        {:ok, :locked}
      end)
      |> Multi.run(:position, fn repo, _changes -> next_position(repo, attrs, prefix) end)
      |> Multi.insert(
        :row,
        fn %{position: position} -> insert_changeset(attrs, position) end,
        prefix: prefix
      )
      |> Multi.merge(fn %{row: row} ->
        Audit.append_multi(
          Multi.new(),
          :audit,
          audit_attrs(actor, "entity_type_extension.create", row, nil, row),
          prefix
        )
      end)
      |> run_audited(prefix, :create)
    else
      {:error, :invalid_schema_name} -> {:error, :not_found}
      {:error, _reason} = error -> error
    end
  end

  @doc """
  Retires the extension `id`. A type that is no longer extensible for the actor answers
  `{:error, :not_found}` like an unknown id. An already retired row answers `{:ok, row}` with no
  write and no audit entry.
  """
  @spec retire_extension_audited(term(), actor(), schema_prefix :: String.t()) ::
          {:ok, EntityTypeExtension.t()} | {:error, term()}
  def retire_extension_audited(id, actor, prefix)
      when is_map(actor) and is_binary(prefix) do
    with {:ok, tenant_id} <- tenant_id(prefix),
         {:ok, uuid} <- cast_id(id),
         %EntityTypeExtension{} = row <- load_row(tenant_id, uuid, prefix),
         {:ok, _definition} <- check_extensible(row.entity_type, Map.get(actor, :user_id), prefix) do
      if row.status == "retired" do
        {:ok, row}
      else
        retire_locked(row, actor, prefix)
      end
    else
      nil -> {:error, :not_found}
      {:error, _reason} = error -> error
    end
  end

  @doc """
  The extensions of `entity_type` ordered by position, retired ones included. `{:error,
  :not_found}` when the type is not extensible for `actor_id` (same check as create).
  """
  @spec list_extensions(term(), String.t() | nil, schema_prefix :: String.t()) ::
          {:ok, [EntityTypeExtension.t()]} | {:error, :not_found}
  def list_extensions(entity_type, actor_id, prefix) when is_binary(prefix) do
    with {:ok, tenant_id} <- tenant_id(prefix),
         {:ok, _definition} <- check_extensible(entity_type, actor_id, prefix) do
      rows =
        Repo.all(
          from(e in EntityTypeExtension,
            where: e.tenant_id == ^tenant_id and e.entity_type == ^entity_type,
            order_by: [asc: e.position]
          ),
          prefix: prefix
        )

      {:ok, rows}
    end
  end

  @doc """
  Validates and normalises an extension spec: `{:ok, string-keyed map}` or `{:error,
  :invalid_extension_spec}`. Pure.
  """
  @spec validate_spec(term()) :: {:ok, map()} | {:error, :invalid_extension_spec}
  def validate_spec(spec) when is_map(spec) and not is_struct(spec) do
    # The size is checked first: nothing below walks or parses an oversized spec.
    with true <- :erlang.external_size(spec) <= @max_spec_bytes,
         {:ok, spec} <- stringify_keys(spec),
         true <- Map.keys(spec) -- @spec_keys == [],
         {:ok, type} <- spec_type(spec),
         true <- spec_flags_ok?(spec),
         true <- spec_enum_ok?(spec, type),
         true <- spec_strings_ok?(spec),
         true <- spec_default_ok?(spec, type) do
      {:ok, Map.put(spec, "type", type)}
    else
      _ -> {:error, :invalid_extension_spec}
    end
  end

  def validate_spec(_spec), do: {:error, :invalid_extension_spec}

  # --- D4 refusal 1 ---------------------------------------------------------------------

  defp check_extensible(entity_type, actor_id, prefix)
       when is_binary(entity_type) and byte_size(entity_type) <= @max_type_name_bytes and
              is_binary(actor_id) do
    if storable_string?(entity_type) do
      check_active_type(entity_type, actor_id, prefix)
    else
      {:error, :not_found}
    end
  end

  defp check_extensible(_entity_type, _actor_id, _prefix), do: {:error, :not_found}

  defp check_active_type(entity_type, actor_id, prefix) do
    case Definitions.get_active_definition_by_name(entity_type, prefix) do
      {:ok, %EntityDefinition{managed_by: nil}} ->
        {:error, :not_found}

      {:ok, %EntityDefinition{definition_json: %{"append_only" => true}}} ->
        {:error, :not_found}

      {:ok, %EntityDefinition{managed_by: module_id} = definition} when is_binary(module_id) ->
        # REQ-550, decision 0067 OP-1, slice I6: a type the module keeps for itself is not
        # extensible. The refusal is the same one as for every other closed type, so a caller
        # cannot tell a closed type from an unknown one (INV-5).
        if Catalog.extensible?(module_id, entity_type) do
          authorize_type(actor_id, entity_type, prefix, definition)
        else
          {:error, :not_found}
        end

      {:ok, %EntityDefinition{} = definition} ->
        authorize_type(actor_id, entity_type, prefix, definition)

      {:error, _reason} ->
        {:error, :not_found}
    end
  end

  defp authorize_type(actor_id, entity_type, prefix, definition) do
    case TypeAccess.authorized?(actor_id, entity_type, prefix) do
      {:ok, :denied} -> {:error, :not_found}
      {:ok, _allowed} -> {:ok, definition}
      {:error, _reason} -> {:error, :not_found}
    end
  end

  # PostgreSQL text and jsonb refuse a zero byte and invalid UTF-8.
  defp storable_string?(value), do: String.valid?(value) and not String.contains?(value, <<0>>)

  # --- D4 refusals 2..4 -----------------------------------------------------------------

  defp check_key(entity_type, name) do
    if is_binary(name) and String.starts_with?(name, "x_") and DDL.valid_identifier?(name) and
         DDL.valid_identifier?(entity_type) do
      :ok
    else
      {:error, {:extension_key_invalid, name}}
    end
  end

  defp check_reserved(%EntityDefinition{definition_json: json}, name) do
    fields =
      case json do
        %{"fields" => fields} when is_list(fields) -> fields
        _ -> []
      end

    if Enum.any?(fields, &(is_map(&1) and Map.get(&1, "name") == name)) do
      {:error, {:extension_key_reserved, name}}
    else
      :ok
    end
  end

  defp check_not_taken(tenant_id, entity_type, name, prefix) do
    taken? =
      Repo.exists?(
        from(e in EntityTypeExtension,
          where: e.tenant_id == ^tenant_id and e.entity_type == ^entity_type and e.name == ^name
        ),
        prefix: prefix
      )

    if taken?, do: {:error, :extension_key_taken}, else: :ok
  end

  # --- spec -----------------------------------------------------------------------------

  defp stringify_keys(spec) do
    Enum.reduce_while(spec, {:ok, %{}}, fn
      {key, value}, {:ok, acc} when is_binary(key) ->
        {:cont, {:ok, Map.put(acc, key, value)}}

      {key, value}, {:ok, acc} when is_atom(key) ->
        {:cont, {:ok, Map.put(acc, Atom.to_string(key), value)}}

      _other, _acc ->
        {:halt, :error}
    end)
  end

  defp spec_type(%{"type" => type}) when is_atom(type) and not is_nil(type),
    do: spec_type(%{"type" => Atom.to_string(type)})

  defp spec_type(%{"type" => type}) when type in @spec_types, do: {:ok, type}
  defp spec_type(_spec), do: :error

  defp spec_flags_ok?(spec) do
    Enum.all?(~w(required non_negative), fn key ->
      not Map.has_key?(spec, key) or is_boolean(spec[key])
    end) and
      Enum.all?(~w(min max), fn key ->
        not Map.has_key?(spec, key) or is_number(spec[key])
      end) and
      (spec["required"] != true or not is_nil(spec["default"])) and
      spec_bounds_ordered?(spec)
  end

  # REQ-550 slice I3 (the review note on `docs/status/after-merge-review-t5649.md`): a spec whose
  # own bounds contradict each other (`min` 10 with `max` 1) can never be satisfied by any value,
  # so it is refused at the door rather than at the first write.
  defp spec_bounds_ordered?(spec) do
    min = Map.get(spec, "min")
    max = Map.get(spec, "max")

    not (is_number(min) and is_number(max) and min > max)
  end

  defp spec_enum_ok?(spec, "enum") do
    case spec["enum_values"] do
      [_ | _] = values -> Enum.all?(values, &is_binary/1)
      _ -> false
    end
  end

  defp spec_enum_ok?(spec, _type), do: not Map.has_key?(spec, "enum_values")

  # Runs after spec_enum_ok?/2, so enum_values is a list of binaries or absent.
  defp spec_strings_ok?(spec) do
    [spec["default"] | Map.get(spec, "enum_values", [])]
    |> Enum.filter(&is_binary/1)
    |> Enum.all?(&storable_string?/1)
  end

  # REQ-550 slice I3: the default must satisfy the spec's OWN bounds and enum, not only its type.
  # A default that the field's own bounds refuse would make every write of the field fail the
  # moment the default is applied (the review note of `after-merge-review-t5649.md`).
  defp spec_default_ok?(%{"default" => default} = spec, type) when not is_nil(default),
    do: default_matches?(type, default, spec) and default_within_bounds?(default, spec)

  defp spec_default_ok?(_spec, _type), do: true

  # The same check, read from a row: a row written BEFORE the bound check existed may carry a
  # default that breaks its own bounds (the check of `validate_spec/1` runs when the row is
  # created, not when it is read). Such a default is not applied: the module write would store a
  # value the field itself refuses (REQ-550 slice I3, design section 5.1 rule 2).
  defp default_ok?(%{"default" => default} = spec) when not is_nil(default) do
    case spec_type(spec) do
      {:ok, type} -> spec_default_ok?(spec, type)
      _other -> false
    end
  end

  defp default_ok?(_spec), do: true

  # The bounds of a numeric field; a string field carries no numeric bound in this layer.
  defp default_within_bounds?(default, spec) when is_number(default) do
    within?(default, Map.get(spec, "min"), :min) and within?(default, Map.get(spec, "max"), :max) and
      non_negative_ok?(default, spec)
  end

  defp default_within_bounds?(_default, _spec), do: true

  defp within?(value, bound, :min) when is_number(bound), do: value >= bound
  defp within?(value, bound, :max) when is_number(bound), do: value <= bound
  defp within?(_value, _bound, _edge), do: true

  defp non_negative_ok?(value, spec),
    do: Map.get(spec, "non_negative") != true or value >= 0

  defp default_matches?("string", value, _spec), do: is_binary(value)
  defp default_matches?("integer", value, _spec), do: is_integer(value)
  defp default_matches?("boolean", value, _spec), do: is_boolean(value)

  defp default_matches?("date", value, _spec),
    do: is_binary(value) and match?({:ok, _}, Date.from_iso8601(value))

  defp default_matches?("datetime", value, _spec),
    do: is_binary(value) and match?({:ok, _, _}, DateTime.from_iso8601(value))

  defp default_matches?("enum", value, spec), do: value in spec["enum_values"]

  # --- create transaction ---------------------------------------------------------------

  defp lock_type!(prefix, entity_type) do
    Repo.query!("SELECT pg_advisory_xact_lock(hashtext($1))", [
      prefix <> ":entity_type_extensions:" <> entity_type
    ])
  end

  defp next_position(repo, attrs, prefix) do
    {count, max_position} =
      repo.one(
        from(e in EntityTypeExtension,
          where: e.tenant_id == ^attrs.tenant_id and e.entity_type == ^attrs.entity_type,
          select: {count(e.id), coalesce(max(e.position), 0)}
        ),
        prefix: prefix
      )

    if count >= @max_per_type do
      {:error, :extension_limit_reached}
    else
      {:ok, max_position + 1}
    end
  end

  defp insert_changeset(attrs, position) do
    %EntityTypeExtension{}
    |> Ecto.Changeset.change(%{
      tenant_id: attrs.tenant_id,
      entity_type: attrs.entity_type,
      kind: "field",
      name: attrs.name,
      spec: attrs.spec,
      position: position,
      status: "active"
    })
    |> Ecto.Changeset.unique_constraint(:name,
      name: :entity_type_extensions_tenant_type_name_index
    )
  end

  # --- retire transaction ---------------------------------------------------------------

  defp retire_locked(row, actor, prefix) do
    Multi.new()
    |> Multi.run(:current, fn repo, _changes ->
      case repo.one(
             from(e in EntityTypeExtension, where: e.id == ^row.id, lock: "FOR UPDATE"),
             prefix: prefix
           ) do
        nil -> {:error, :not_found}
        current -> {:ok, current}
      end
    end)
    |> Multi.merge(fn %{current: current} ->
      if current.status == "retired" do
        Multi.new() |> Multi.put(:row, current)
      else
        Multi.new()
        |> Multi.update(
          :row,
          Ecto.Changeset.change(current, %{
            status: "retired",
            updated_at: DateTime.utc_now()
          }),
          prefix: prefix
        )
        |> Multi.merge(fn %{row: updated} ->
          Audit.append_multi(
            Multi.new(),
            :audit,
            audit_attrs(actor, "entity_type_extension.retire", updated, current, updated),
            prefix
          )
        end)
      end
    end)
    |> run_audited(prefix, :retire)
  end

  # --- shared ---------------------------------------------------------------------------

  # Audit.insert_entry raises on a database failure and Repo.transaction does not convert a
  # raise, so it is rescued here (INV-8); only the exception module is logged (INV-4).
  defp run_audited(multi, prefix, op) do
    case Repo.transaction(multi, prefix: prefix) do
      {:ok, %{row: row}} ->
        {:ok, row}

      {:error, :position, :extension_limit_reached, _changes} ->
        {:error, :extension_limit_reached}

      {:error, :current, :not_found, _changes} ->
        {:error, :not_found}

      {:error, :row, %Ecto.Changeset{}, _changes} ->
        {:error, :extension_key_taken}

      {:error, _step, reason, _changes} ->
        {:error, {:transaction_failed, reason}}
    end
  rescue
    error ->
      Logger.error("entity type extension #{op} failed: #{inspect(error.__struct__)}")
      {:error, {:transaction_failed, error}}
  end

  defp audit_attrs(actor, action, row, before_row, after_row) do
    %{
      actor_id: Map.get(actor, :user_id),
      action: action,
      resource_type: "entity_type_extension",
      resource_id: row.id,
      before_state: state(before_row),
      after_state: state(after_row),
      trace_id: Map.get(actor, :trace_id)
    }
  end

  defp state(nil), do: nil

  defp state(row) do
    %{
      entity_type: row.entity_type,
      name: row.name,
      kind: row.kind,
      spec: row.spec,
      position: row.position,
      status: row.status
    }
  end

  defp tenant_id(prefix) do
    case TenantProvisioning.tenant_id_for_schema_name(prefix) do
      {:ok, tenant_id} -> {:ok, tenant_id}
      {:error, _reason} -> {:error, :not_found}
    end
  end

  defp cast_id(id) when is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, :not_found}
    end
  end

  defp cast_id(_id), do: {:error, :not_found}

  defp load_row(tenant_id, id, prefix) do
    Repo.one(
      from(e in EntityTypeExtension, where: e.id == ^id and e.tenant_id == ^tenant_id),
      prefix: prefix
    )
  end

  defp fetch_attr(attrs, key), do: Map.get(attrs, key, Map.get(attrs, Atom.to_string(key)))
end

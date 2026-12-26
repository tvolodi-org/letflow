defmodule Letflow.Modules.CatalogItems.Items do
  @moduledoc """
  Write path of one hand-made `catalog_item` (REQ-962, GUI audit run 2 N2): `create_item/3`, called
  through `Letflow.Modules.CatalogItems`. The module is the Owner of its own types, so the record is
  written through `Letflow.Entities.Records` with the module authority (the shape of
  `Letflow.Modules.CatalogItems.Lots`).

  One transaction under a tenant advisory lock writes the record and appends exactly one audit entry
  `catalog_item.created` (`before_state` nil, `after_state` the stored field values); a refusal writes
  neither. Every value is checked before `Records` is called, because `Records` raises on a malformed value.

  An item made here has no external ref and there is no update or retire route: the import upserts by
  external ref, so it never addresses this item, and the unique code refuses a second one. The audit
  failure branch (`{:error, :audit_failed}`, the route answers 500) is the code path of the lot writers'
  audit and is not forced by the item test (it needs DDL).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.Entities.ImportRow
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Records
  alias Letflow.EventStore.IdempotencyRecord
  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @type_name "catalog_item"
  @create_keys ~w(code name base_uom_id kind tracking_policy default_location_id density_kg_per_l net_mass_kg net_volume_l)
  @kinds ~w(material service)
  @policies ~w(none lot serial expiry)
  @decimals ~w(density_kg_per_l net_mass_kg net_volume_l)
  @max_decimal_bytes 64
  @kept ["record_id", "entity_type"]

  @doc """
  Creates an active item. `attrs` (string keys): `code`, `name`, `base_uom_id` (an active `catalog_uom`) and
  `kind` are required; `tracking_policy`, `default_location_id` (an active `location_node`) and the three
  positive decimals are optional (nil is dropped). `active` and the external ref are never accepted.

  Refusals: `{:field_not_allowed, key}`, `{:field_invalid, field}`, `:uom_not_found`, `:uom_inactive`,
  `:location_not_found`, `:location_inactive`, the record errors of `Records.create_record/3`
  (a second code is `{:record_payload_invalid, violations}`), `:idempotency_key_reuse`, `:audit_failed`.
  `opts` is a map with `:actor_id` (uuid) and `:idempotency_key` (text).
  """
  @spec create_item(String.t(), map(), map()) :: {:ok, map()} | {:error, term()}
  def create_item(prefix, attrs, opts) when is_binary(prefix) and is_map(opts) do
    {actor, idem} = opts!(opts)

    if is_map(attrs) do
      persist(prefix, actor, idem, attrs)
    else
      {:error, {:field_invalid, "attrs"}}
    end
  end

  defp persist(prefix, actor, idem, attrs) do
    if replay?(prefix, idem) do
      # A claimed key goes to Records alone and returns the original or the reuse error; no second audit.
      with {:ok, fv} <- prepare(prefix, attrs),
           {:ok, record_id} <- write(prefix, fv, actor, idem) do
        ReadApi.lookup(prefix, record_id, [@type_name])
      end
    else
      Repo.transaction(fn ->
        lock!(prefix)

        with {:ok, fv} <- prepare(prefix, attrs),
             {:ok, record_id} <- write(prefix, fv, actor, idem),
             {:ok, item} <- ReadApi.lookup(prefix, record_id, [@type_name]),
             :ok <- audit(prefix, actor, record_id, Map.drop(item, @kept)) do
          item
        else
          {:error, reason} -> Repo.rollback(reason)
        end
      end)
    end
  end

  defp replay?(prefix, idem),
    do:
      Repo.exists?(from(i in IdempotencyRecord, where: i.idempotency_key == ^idem),
        prefix: prefix
      )

  defp lock!(prefix) do
    Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
      prefix <> ":catalog_item"
    ])

    :ok
  end

  defp write(prefix, fv, actor, idem) do
    attrs = %{entity_type: @type_name, field_values: fv, actor_id: actor, idempotency_key: idem}

    # scope-all: SEC-518-R1 (catalog_items module, tenant-wide type; own-record system path)
    case Records.create_record(attrs, prefix, ManagedTypes.owner_for!(CatalogItems)) do
      {:ok, %{record: record}} -> {:ok, record.record_id}
      {:error, _} = err -> err
    end
  end

  # INV-8: Audit raises on a database failure; the rescue turns the raise into a refusal.
  defp audit(prefix, actor, record_id, after_state) do
    entry = %{
      actor_id: actor,
      action: "catalog_item.created",
      resource_type: @type_name,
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

  # --- preparation ----------------------------------------------------------------------------

  defp prepare(prefix, attrs) do
    with :ok <- ImportRow.check_keys(attrs, @create_keys),
         :ok <- check_text(attrs, "code"),
         :ok <- check_text(attrs, "name"),
         :ok <- check_enum(attrs, "kind", @kinds, true),
         :ok <- check_enum(attrs, "tracking_policy", @policies, false),
         :ok <- check_decimals(attrs),
         {:ok, uom} <- check_ref(prefix, Map.get(attrs, "base_uom_id"), "catalog_uom", :uom),
         {:ok, loc} <- check_optional_location(prefix, Map.get(attrs, "default_location_id")) do
      fv =
        attrs
        |> Enum.reject(fn {_k, v} -> is_nil(v) end)
        |> Map.new()
        |> Map.put("base_uom_id", uom)
        |> Map.put("active", true)
        |> put_unless_nil("default_location_id", loc)

      {:ok, fv}
    end
  end

  defp put_unless_nil(map, _k, nil), do: map
  defp put_unless_nil(map, k, v), do: Map.put(map, k, v)

  defp check_text(attrs, key) do
    v = Map.get(attrs, key)

    if is_binary(v) and String.trim(v) != "", do: :ok, else: {:error, {:field_invalid, key}}
  end

  defp check_enum(attrs, key, allowed, required?) do
    case Map.get(attrs, key) do
      nil when not required? -> :ok
      v when is_binary(v) -> if v in allowed, do: :ok, else: {:error, {:field_invalid, key}}
      _ -> {:error, {:field_invalid, key}}
    end
  end

  defp check_decimals(attrs) do
    Enum.find_value(@decimals, :ok, fn field ->
      case Map.get(attrs, field) do
        nil -> nil
        v -> if positive_decimal?(v), do: nil, else: {:error, {:field_invalid, field}}
      end
    end)
  end

  # The rule of the import row (Import.validate_positive_decimals): integer or decimal text above zero.
  # A JSON float is left to the definition (record_payload_invalid).
  defp positive_decimal?(v) when is_integer(v), do: v > 0

  defp positive_decimal?(v) when is_binary(v) and byte_size(v) <= @max_decimal_bytes do
    case Decimal.parse(v) do
      {%Decimal{} = d, ""} -> Decimal.gt?(d, 0)
      _ -> false
    end
  end

  defp positive_decimal?(v) when is_float(v), do: v > 0
  defp positive_decimal?(_), do: false

  defp check_optional_location(_prefix, nil), do: {:ok, nil}
  defp check_optional_location(prefix, id), do: check_ref(prefix, id, "location_node", :location)

  defp check_ref(prefix, id, type, tag) do
    with {:ok, uuid} <- Ecto.UUID.cast(id),
         {:ok, %{"entity_type" => ^type} = rec} <- ReadApi.lookup(prefix, uuid, [type]) do
      if rec["active"] == true, do: {:ok, uuid}, else: {:error, inactive(tag)}
    else
      _ -> {:error, not_found(tag)}
    end
  end

  defp not_found(:uom), do: :uom_not_found
  defp not_found(:location), do: :location_not_found
  defp inactive(:uom), do: :uom_inactive
  defp inactive(:location), do: :location_inactive

  defp opts!(opts) do
    actor = Map.get(opts, :actor_id)
    idem = Map.get(opts, :idempotency_key)

    unless is_binary(actor) and match?({:ok, _}, Ecto.UUID.cast(actor)),
      do: raise(ArgumentError, "create_item/3 opts :actor_id must be a uuid")

    unless is_binary(idem),
      do: raise(ArgumentError, "create_item/3 opts :idempotency_key must be text")

    {actor, idem}
  end
end

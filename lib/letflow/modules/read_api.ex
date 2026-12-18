defmodule Letflow.Modules.ReadApi do
  @moduledoc """
  Shared body of the foundation modules' read API (decision 0050 D2; GH #2905): `lookup/3` and
  `active?/3` for a module that owns a fixed list of entity types. `Letflow.Modules.Org` and
  `Letflow.Modules.CatalogItems` delegate to it, so the contract lives in one place.

  Contract: `{:ok, record_map} | {:error, :not_found}`. The map has string keys `"record_id"`,
  `"entity_type"` and every stored field value. A non-uuid id, an unknown uuid, a soft-deleted
  record and a non-text `prefix` are all `{:error, :not_found}`, never a raise. Isolation is by
  `prefix` alone (derived server-side from the authenticated tenant, never from HTTP input).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.Record.Latest
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @doc "The live record `id` in tenant schema `prefix`, searched across `types` in order."
  @spec lookup(prefix :: term(), id :: term(), types :: [String.t()]) ::
          {:ok, map()} | {:error, :not_found}
  def lookup(prefix, id, types) when is_binary(prefix) do
    with {:ok, record_id} <- Ecto.UUID.cast(id),
         {:ok, row} <- first_live(prefix, record_id, types) do
      {:ok, to_map(row)}
    else
      _ -> {:error, :not_found}
    end
  end

  def lookup(_prefix, _id, _types), do: {:error, :not_found}

  @doc "True only for an existing, non-deleted record of `types` whose `active` field is `true`."
  @spec active?(prefix :: term(), id :: term(), types :: [String.t()]) :: boolean()
  def active?(prefix, id, types) do
    match?({:ok, %{"active" => true}}, lookup(prefix, id, types))
  end

  @doc """
  The live record of entity type `type` (a member of `types`) whose stored `external_ref_system`
  field equals `system` and `external_ref_id` field equals `id` (GH #3773 / REQ-727). The same map
  as `lookup/3`. No such record, a soft-deleted one, a type outside `types` and any non-text
  argument are `{:error, :not_found}`, never a raise. Isolation is by `prefix` alone. All values
  are bound parameters (INV-7); the field pair is the one the master import functions write.
  """
  @spec lookup_by_external_ref(
          prefix :: term(),
          type :: term(),
          system :: term(),
          id :: term(),
          types :: [String.t()]
        ) :: {:ok, map()} | {:error, :not_found}
  def lookup_by_external_ref(prefix, type, system, id, types)
      when is_binary(prefix) and is_binary(type) and is_binary(system) and is_binary(id) and
             is_list(types) do
    with true <- type in types,
         true <- String.valid?(system) and String.valid?(id),
         {:ok, _tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         %Latest{} = row <-
           Repo.one(
             from(r in Latest,
               where:
                 r.entity_type == ^type and not r.deleted and
                   fragment("?->>'external_ref_system' = ?", r.field_values, ^system) and
                   fragment("?->>'external_ref_id' = ?", r.field_values, ^id),
               limit: 1
             ),
             prefix: prefix
           ) do
      {:ok, to_map(row)}
    else
      _ -> {:error, :not_found}
    end
  end

  def lookup_by_external_ref(_prefix, _type, _system, _id, _types), do: {:error, :not_found}

  @doc """
  Every live (not soft-deleted) record of entity type `type` in tenant schema `prefix` whose
  `active` field is `true`, ordered by record id (REQ-741 / GH #3879). The same maps as `lookup/3`.
  A non-text `prefix` or `type` and a prefix that is not a tenant schema are `{:error, :not_found}`,
  never a raise. Isolation is by `prefix` alone (INV-1, INV-6); all values are bound (INV-7). The
  list is not capped.
  """
  @spec list_active(prefix :: term(), type :: term()) :: {:ok, [map()]} | {:error, :not_found}
  def list_active(prefix, type) when is_binary(prefix) and is_binary(type) do
    with {:ok, _tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix) do
      rows =
        Repo.all(
          from(r in Latest,
            where:
              r.entity_type == ^type and not r.deleted and
                fragment("?->>'active' = 'true'", r.field_values),
            order_by: r.record_id
          ),
          prefix: prefix
        )

      {:ok, Enum.map(rows, &to_map/1)}
    else
      _ -> {:error, :not_found}
    end
  end

  def list_active(_prefix, _type), do: {:error, :not_found}

  defp first_live(_prefix, _record_id, []), do: {:error, :not_found}

  defp first_live(prefix, record_id, [type | rest]) do
    case Latest.get_live(record_id, type, prefix) do
      {:ok, _row} = found -> found
      _ -> first_live(prefix, record_id, rest)
    end
  end

  defp to_map(%Latest{} = row) do
    Map.merge(row.field_values, %{"record_id" => row.record_id, "entity_type" => row.entity_type})
  end

  @doc """
  The live records of one `type` among `ids` in tenant schema `prefix`, in one read. An id that
  `lookup/3` would answer `:not_found` for is absent from the list.
  """
  @spec lookup_many(prefix :: String.t(), ids :: [term()], type :: String.t()) :: [map()]
  def lookup_many(prefix, ids, type) when is_binary(prefix) and is_list(ids) do
    case for(id <- ids, {:ok, uuid} <- [Ecto.UUID.cast(id)], uniq: true, do: uuid) do
      [] ->
        []

      uuids ->
        from(r in Latest,
          where: r.entity_type == ^type and not r.deleted and r.record_id in ^uuids
        )
        |> Repo.all(prefix: prefix)
        |> Enum.map(&to_map/1)
    end
  end
end

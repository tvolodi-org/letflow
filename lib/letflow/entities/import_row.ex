defmodule Letflow.Entities.ImportRow do
  @moduledoc """
  The row checks the master-data imports share (core extraction slice S3): one row of an import
  file reaches a module's `import_*` function as a map of cells, and every module refuses the
  same shapes in the same order before it writes anything. The four copies
  (`Letflow.Modules.Assets.Import`, `Locations.Import`, `Org.Import`,
  `CatalogItems.LotImport`) now call this module.

  Pure apart from `transact/1`, which is a plain `Repo.transaction` wrapper with no tenant prefix
  of its own (the caller's writes carry theirs). The module reads no tenant data. The error term
  of a missing cell is the caller's: assets `{:asset_field_required, header}`, locations, org and
  catalog lots `{:field_invalid, header}`. Cell text never goes into an error tuple.
  """

  alias Letflow.Repo

  @doc """
  The first key of `attrs` (sorted) that is not in `allowed`: `{:error, {:field_not_allowed, key}}`,
  else `:ok`. One check for the module write paths (create/update key lists).

  An `x_` key is NOT a caller key: it belongs to the tenant's extension layer, and a module route
  that takes a record document DROPS it instead of refusing it (REQ-550 slice I3, design
  `docs/design/x-values-on-module-managed-types.md` section 5.3). The stored value stays and the
  document the module writes never carries the key (`Letflow.Entities.Records` drops it for an
  `Owner` write, design section 5.1).

  The import path keeps refusing an `x_` column: a file's columns are checked by `check_cells/3`
  before this check runs, and an import is an explicit column list written by a person, not an
  echo of a stored document (owner choice C3).
  """
  @spec check_keys(map(), [String.t()]) :: :ok | {:error, {:field_not_allowed, String.t()}}
  def check_keys(attrs, allowed) do
    case attrs
         |> Map.keys()
         |> Enum.reject(&(&1 in allowed))
         |> Enum.reject(&extension_key?/1)
         |> Enum.sort() do
      [] -> :ok
      [key | _] -> {:error, {:field_not_allowed, key}}
    end
  end

  # The tenant layer's key prefix (decision 0067 D2). The layer itself is
  # `Letflow.Entities.TypeExtensions`; this module must not depend on it (the module write paths
  # depend on this one), so the prefix is stated here as well.
  @extension_prefix "x_"

  @doc """
  True for a key of the tenant's extension layer (a key that starts with `x_`).

  ONE predicate for every module write path that refuses a key of a body (REQ-550 slice I3, design
  `docs/design/x-values-on-module-managed-types.md` section 5.3): a module route that takes a
  record document DROPS an `x_` key instead of refusing it, and every module that keeps its own
  key allow-list asks this function. A key that is not a binary is not a key of the layer.
  """
  @spec extension_key?(term()) :: boolean()
  def extension_key?(key), do: is_binary(key) and String.starts_with?(key, @extension_prefix)

  @doc "True for a binary with something other than whitespace in it."
  @spec text?(term()) :: boolean()
  def text?(v), do: is_binary(v) and String.trim(v) != ""

  @doc "The shape of an e-mail address: one `@`, a dot in the domain, no white space (`\\z`: no newline)."
  @spec email?(term()) :: boolean()
  def email?(v), do: is_binary(v) and Regex.match?(~r/\A[^\s@]+@[^\s@]+\.[^\s@]+\z/, v)

  @doc """
  Refuses a retired-flag column and any column outside `importable` and `ignored`:
  `{:error, {:field_not_allowed, "active"}}` first, then `{:error, :field_not_allowed}`.
  """
  @spec check_cells(map(), [String.t()], [String.t()]) ::
          :ok | {:error, {:field_not_allowed, String.t()} | :field_not_allowed}
  def check_cells(cells, importable, ignored) do
    keys = Map.keys(cells)

    cond do
      "active" in keys ->
        {:error, {:field_not_allowed, "active"}}

      Enum.any?(keys, &(&1 not in importable and &1 not in ignored)) ->
        {:error, :field_not_allowed}

      true ->
        :ok
    end
  end

  @doc """
  The first header of `required` (in list order) whose cell is not non-blank text becomes
  `error_fun.(header)`; `:ok` when all are present.
  """
  @spec check_required(map(), [String.t()], (String.t() -> term())) :: :ok | {:error, term()}
  def check_required(cells, required, error_fun) when is_function(error_fun, 1) do
    case Enum.find(required, &(not text?(Map.get(cells, &1)))) do
      nil -> :ok
      header -> {:error, error_fun.(header)}
    end
  end

  @doc """
  Runs `fun` in a transaction: `{:ok, result}` commits and returns `{:ok, result}`;
  `{:error, reason}` rolls back and returns `{:error, reason}`.
  """
  @spec transact((-> {:ok, term()} | {:error, term()})) :: {:ok, term()} | {:error, term()}
  def transact(fun) do
    Repo.transaction(fn ->
      case fun.() do
        {:ok, result} -> result
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end
end

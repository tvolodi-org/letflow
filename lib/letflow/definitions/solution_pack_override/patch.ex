defmodule Letflow.Definitions.SolutionPackOverride.Patch do
  @moduledoc """
  Custom `Ecto.Type` for the jsonb column `solution_pack_overrides.patch`.

  The column has no shape constraint, so a row written by a path other than the product's writer
  (a data migration, a manual repair) can hold any JSON value. The built-in `:map` type refuses
  such a value while the row is **loaded** (`Ecto.Type.load/2` requires `is_map/1`), so the row
  cannot be read at all and every reader of it raises (INV-8).

  The shape is therefore guarded on each side, where it belongs:
    * the writer refuses a patch that is not a map (`cast/1` below, and
      `Letflow.Definitions.SolutionPackOverrides.check_patch/4` before the changeset);
    * the reader tolerates any stored value (`load/1` below) and decides the outcome itself
      (`Letflow.Definitions.PackUpdateOverrides.evaluate/5`: a patch that is not a map is read
      as an `:override_conflict`, because it cannot prove that the patched paths are untouched).

  The storage type stays `:map`, so the Postgres adapter picks the identical jsonb wire encoding
  a plain `:map` field would.
  """

  use Ecto.Type

  @impl true
  def type, do: :map

  @impl true
  def cast(value) when is_map(value), do: {:ok, value}
  def cast(_value), do: :error

  @impl true
  def load(value), do: {:ok, value}

  @impl true
  def dump(value), do: {:ok, value}
end

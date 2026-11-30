defmodule Letflow.Engine.ModuleOutputs do
  @moduledoc """
  The OUTPUT channel of a `module_call` step (T-3451, gap G1-A; decision 0094, amendment of
  2026-11-30 on module outputs).

  A write handler may answer `{:ok, multi, outputs}`. This module decides what of that answer
  may become instance variables. Pure and total (INV-8): the engine and the definition rules
  read the same two questions here.

    * `declared_type/2` -- the type name a step's `writes` mapping must give for an output name
      of the entry (`nil` when the entry declares no such output, or one the mapping cannot
      name);
    * `cut/3` -- the values that are merged: only the names that the step declares AND the entry
      declares as outputs, each of the declared type, JSON-native (the merged value is the one
      stored in `SERVICE_TASK_COMPLETED.decoded_body`, which replay folds verbatim) and within a
      byte bound. A reserved key anywhere in the handler's answer refuses the whole answer, even
      when the step did not declare it. A declared name the handler did not return is not
      written (as for a platform call).
  """

  alias Letflow.Engine.VariableMerge
  alias Letflow.PlatformFunctions.Entry

  # The declaration names of the typed step mapping (`Letflow.Definitions.StepMapping`).
  @declared_types %{
    string: "string",
    uuid: "string",
    number: "number",
    integer: "integer",
    boolean: "boolean",
    object: "object",
    array: "array"
  }

  # The bound on the strings, keys and scalars of one call's merged outputs together.
  @max_bytes 65_536

  @doc "The bound on one call's merged outputs, in bytes."
  @spec max_bytes() :: pos_integer()
  def max_bytes, do: @max_bytes

  @doc "The `writes` type name of the entry's output `name`, or `nil`."
  @spec declared_type(Entry.t(), term()) :: String.t() | nil
  def declared_type(%Entry{outputs: outputs}, name) do
    case Enum.find(outputs, &(&1.name == name)) do
      %{type: type} -> Map.get(@declared_types, type)
      nil -> nil
    end
  end

  @doc """
  The outputs of `answer` (a handler's output map) that a step declaring `names` may merge, or
  `{:error, :output_rejected}`.
  """
  @spec cut(Entry.t(), term(), [String.t()]) :: {:ok, map()} | {:error, :output_rejected}
  def cut(%Entry{outputs: declared} = entry, answer, names)
      when is_map(answer) and not is_struct(answer) and is_list(names) do
    allowed = Enum.filter(names, fn name -> Enum.any?(declared, &(&1.name == name)) end)
    values = Map.take(answer, allowed)

    with [] <- VariableMerge.reserved_keys(answer),
         true <- Enum.all?(values, fn {name, value} -> typed?(entry, name, value) end),
         left when is_integer(left) <- spend(values, @max_bytes) do
      {:ok, values}
    else
      _refused -> {:error, :output_rejected}
    end
  end

  def cut(_entry, _answer, _names), do: {:error, :output_rejected}

  defp typed?(%Entry{outputs: outputs}, name, value) do
    case Enum.find(outputs, &(&1.name == name)) do
      %{type: :string} -> is_binary(value)
      # 36 bytes: `Ecto.UUID.cast/1` also takes the 16 raw bytes, which are not JSON text.
      %{type: :uuid} -> is_binary(value) and byte_size(value) == 36 and uuid?(value)
      %{type: :number} -> is_number(value)
      %{type: :integer} -> is_integer(value)
      %{type: :boolean} -> is_boolean(value)
      %{type: :object} -> is_map(value)
      %{type: :array} -> is_list(value)
      _unknown -> false
    end
  end

  defp uuid?(value), do: match?({:ok, _}, Ecto.UUID.cast(value))

  # What is left of the byte budget after `value`, or `:refused` (over the bound, or not a JSON
  # value). The size of a string is taken BEFORE its encoding is checked.
  defp spend(_value, left) when is_integer(left) and left < 0, do: :refused
  defp spend(_value, :refused), do: :refused

  defp spend(value, left) when is_binary(value) do
    rest = left - byte_size(value) - 1
    if rest >= 0 and String.valid?(value), do: rest, else: :refused
  end

  defp spend(value, left) when is_boolean(value) or is_nil(value), do: bounded(left - 1)
  defp spend(value, left) when is_float(value), do: bounded(left - 8)

  # An integer is bounded by its own size: a bignum is not a small value.
  defp spend(value, left) when is_integer(value),
    do: bounded(left - :erlang.external_size(value))

  defp spend([], left), do: bounded(left - 1)

  defp spend([head | tail], left) when is_list(tail),
    do: spend(tail, spend(head, bounded(left - 1)))

  defp spend(value, left) when is_map(value) and not is_struct(value) do
    Enum.reduce_while(value, bounded(left - 1), fn
      {key, item}, acc when is_binary(key) ->
        case spend(item, spend(key, acc)) do
          :refused -> {:halt, :refused}
          rest -> {:cont, rest}
        end

      _non_string_key, _acc ->
        {:halt, :refused}
    end)
  end

  defp spend(_value, _left), do: :refused

  defp bounded(left) when is_integer(left) and left >= 0, do: left
  defp bounded(_left), do: :refused
end

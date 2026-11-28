defmodule Letflow.Definitions.Startable do
  @moduledoc """
  Which menu entries may this caller start (T-3297, START-2a)? The data of
  `GET /definitions/startable`.

  A definition is listed when it is ACTIVE, declares a well-formed `entry`
  (`Letflow.Definitions.Entry`) and `Letflow.Engine.check_startable/2` -- the definition
  checks of `Letflow.Engine.create/2` itself -- admits the caller. A definition the caller may
  not start is ABSENT, never marked as forbidden (INV-5): the answer does not say that it
  exists. The ROUTE permission of a start (`:InstancesStart`) is checked by the router before
  it calls this module.

  `may_start` is `false` only for a listed definition that nobody can start right now: its
  activator lost the authority and it waits for re-activation. The caller passed every
  authority check to learn that.

  At most `max_entries/0` entry-carrying definitions are examined; `truncated` says that
  there were more.
  """

  alias Letflow.Definitions
  alias Letflow.Definitions.Entry
  alias Letflow.Engine

  @max_entries 100

  @type item :: %{
          name: String.t(),
          label: %{String.t() => String.t()},
          group: String.t(),
          may_start: boolean()
        }

  @doc "The bound on the number of definitions examined."
  @spec max_entries() :: pos_integer()
  def max_entries, do: @max_entries

  @doc """
  The entries the caller may start, ordered by definition name. `opts` are the start options of
  `Letflow.Engine.create/2`: `:prefix` and `:auth_context` (with `:role_overlay`).
  """
  @spec list(keyword()) :: {:ok, %{items: [item()], truncated: boolean()}} | {:error, term()}
  def list(opts) when is_list(opts) do
    with {:ok, rows} <- Definitions.list_active_with_entry(@max_entries + 1, opts) do
      {examined, rest} = Enum.split(rows, @max_entries)
      {:ok, %{items: Enum.flat_map(examined, &item(&1, opts)), truncated: rest != []}}
    end
  end

  # A row stored before the entry rule may carry a malformed `entry`: it is no menu entry.
  defp item(definition, opts) do
    with {:ok, entry} <- Entry.parse(definition.graph),
         {:ok, may_start} <- may_start(Engine.check_startable(definition, opts)) do
      [%{name: definition.name, label: entry.label, group: entry.group, may_start: may_start}]
    else
      _hidden -> []
    end
  end

  defp may_start(:ok), do: {:ok, true}
  defp may_start({:error, :definition_needs_reactivation}), do: {:ok, false}
  defp may_start({:error, _hidden}), do: :hidden
end

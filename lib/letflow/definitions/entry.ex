defmodule Letflow.Definitions.Entry do
  @moduledoc """
  The definition attribute `entry` (T-3297, START-2a; process start design record section 6.1):
  a definition that declares it has a MENU ENTRY, from which a person starts an instance.

  ## Where it lives

  In the definition's graph document, beside `nodes` and `edges`:

      "entry": {
        "label": {"en": "Register tenant", "ru": "...", "kk": "..."},
        "group": "platform",
        "permission_hint": "TenantsManage"
      }

  The graph document is what every copy path already carries (export and import, promotion,
  rollback, solution pack install, the instance snapshot), so the attribute travels with its
  version and needs no column. A write that replaces the graph replaces the attribute too.
  An absent or `null` `entry` means "no menu entry".

  ## Shape (closed)

    * `label` -- exactly the three languages `en`, `ru`, `kk`, each a non-blank string of at
      most 256 bytes with no control character;
    * `group` -- the menu group, a key of at most 64 characters
      (`a-z`, then `a-z 0-9 _ -`);
    * `permission_hint` -- optional, a permission-like name of at most 64 characters. It is a
      HINT ONLY: nothing reads it to decide anything. Who may start is decided by the start
      checks of `Letflow.Engine.create/2` (`Letflow.Engine.check_startable/2`).

  ## Where it is checked

  `validate/1` runs at every write path of a graph (create, import, pack install, PUT and
  PATCH); `violations/1` at every activation path (activate, reactivate, version rollback,
  promotion) and in the designer's live check.
  The messages are fixed texts: no caller value is echoed.

  Pure: no query, no clock, never raises.
  """

  alias Letflow.Definitions.Graph

  @locales ["en", "kk", "ru"]
  @keys ["group", "label", "permission_hint"]
  @max_label_bytes 256
  @max_name_bytes 64
  @group_pattern ~r/\A[a-z][a-z0-9_-]*\z/
  @hint_pattern ~r/\A[A-Za-z][A-Za-z0-9_]*\z/

  @type t :: %{label: %{String.t() => String.t()}, group: String.t()}

  @doc """
  The menu entry a graph document declares: `:none` when it declares none, `{:ok, entry}` for
  a well-formed one (the hint is dropped), `{:error, messages}` otherwise.
  """
  @spec parse(term()) :: :none | {:ok, t()} | {:error, [String.t()]}
  def parse(graph_map) when is_map(graph_map) do
    case Map.get(graph_map, "entry") do
      nil -> :none
      entry -> parse_entry(entry)
    end
  end

  def parse(_other), do: :none

  @doc "The graph violations of the declared menu entry; `[]` when there is none or it is well-formed."
  @spec violations(term()) :: [Graph.Violation.t()]
  def violations(graph_map) do
    case parse(graph_map) do
      {:error, messages} ->
        Enum.map(messages, &%Graph.Violation{code: :definition_entry_invalid, message: &1})

      _none_or_ok ->
        []
    end
  end

  @doc "`violations/1` in the result shape of the `Letflow.Definitions.Graph` validators."
  @spec validate(term()) :: %{valid: boolean(), violations: [Graph.Violation.t()]}
  def validate(graph_map) do
    violations = violations(graph_map)
    %{valid: violations == [], violations: violations}
  end

  defp parse_entry(entry) when is_map(entry) and not is_struct(entry) do
    errors =
      unknown_key_errors(entry) ++
        label_errors(Map.get(entry, "label")) ++
        group_errors(Map.get(entry, "group")) ++
        hint_errors(Map.get(entry, "permission_hint"))

    case errors do
      [] -> {:ok, %{label: Map.fetch!(entry, "label"), group: Map.fetch!(entry, "group")}}
      errors -> {:error, errors}
    end
  end

  defp parse_entry(_other), do: {:error, ["'entry' must be an object"]}

  defp unknown_key_errors(entry) do
    if Enum.all?(Map.keys(entry), &(&1 in @keys)),
      do: [],
      else: ["'entry' may carry only 'label', 'group' and 'permission_hint'"]
  end

  defp label_errors(label) when is_map(label) and not is_struct(label) do
    if map_size(label) == length(@locales) and Enum.all?(@locales, &text?(Map.get(label, &1))),
      do: [],
      else: [label_message()]
  end

  defp label_errors(_other), do: [label_message()]

  defp label_message,
    do:
      "'entry.label' must carry exactly 'en', 'ru' and 'kk', each a non-blank text of at most " <>
        "#{@max_label_bytes} bytes without control characters"

  # The byte bound comes before any per-character work.
  defp text?(value) when is_binary(value) and byte_size(value) <= @max_label_bytes do
    String.valid?(value) and String.trim(value) != "" and
      not String.match?(value, ~r/\p{Cc}/u)
  end

  defp text?(_other), do: false

  defp group_errors(group) do
    if name?(group, @group_pattern),
      do: [],
      else: ["'entry.group' must be a key of at most #{@max_name_bytes} characters (a-z 0-9 _ -)"]
  end

  defp hint_errors(nil), do: []

  defp hint_errors(hint) do
    if name?(hint, @hint_pattern),
      do: [],
      else: [
        "'entry.permission_hint' must be a permission name of at most #{@max_name_bytes} characters"
      ]
  end

  defp name?(value, pattern) when is_binary(value) and byte_size(value) <= @max_name_bytes,
    do: Regex.match?(pattern, value)

  defp name?(_other, _pattern), do: false
end

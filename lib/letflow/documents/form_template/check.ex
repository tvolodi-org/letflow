defmodule Letflow.Documents.FormTemplate.Check do
  @moduledoc """
  The warnings of an uploaded company template (decision 0089 D3, amended by the owner direction
  of 27 Dec 2026: a company's own template accepts ANY content, so nothing here refuses).

  Read from the same joined tree the package writer receives: the names of the `{{name}}` marks
  the filler replaces that the form does not know (they print blank), and the parts that hold a
  `{{` the filler cannot replace (a mark written another way, or split in a way the join does not
  undo; it prints as typed).
  """
  alias Letflow.Documents.FormTemplate.{Keys, Xml}

  @placeholder ~r/\{\{([a-z0-9_.]{1,64})\}\}/
  @filled ~r/^word\/(document|header[0-9]+|footer[0-9]+)\.xml$/
  @max_warnings 100

  @doc "Whether the part is one the filler replaces placeholders in: the body, headers and footers."
  @spec filled_part?(String.t()) :: boolean()
  def filled_part?(name), do: Regex.match?(@filled, name)

  @doc "Every name of every `{{name}}` mark of the filled parts, repeats included."
  @spec names(map()) :: [{String.t(), :document | :header | :footer}]
  def names(parts) do
    for {part, tree} <- Enum.sort(parts),
        filled_part?(part),
        t <- Xml.named(tree, "w:t"),
        [_, name] <- Regex.scan(@placeholder, Xml.text(t)),
        do: {name, place(part)}
  end

  @doc """
  The warnings: `%{code, name, place}`; a name is only ever a bare placeholder name.
  `constants` (T-5365) are the company's constants: a name one of them sets is known, and a
  name that a constant and the form both fill is warned as `constant_replaces_system`.
  """
  @spec warnings(map(), [{String.t(), atom()}], Keys.t(), map()) :: [map()]
  def warnings(parts, names, keys, constants \\ %{}) do
    system = Keys.known(keys)
    own = own_names(constants)
    used = Enum.uniq_by(names, &elem(&1, 0))

    unknown =
      for {name, part} <- used,
          not MapSet.member?(system, name),
          not MapSet.member?(own, name),
          do: %{code: "unknown_name", name: name, place: %{part: part}}

    replaced =
      for {name, part} <- used,
          MapSet.member?(system, name),
          MapSet.member?(own, name),
          do: %{code: "constant_replaces_system", name: name, place: %{part: part}}

    Enum.take(not_filled(parts) ++ replaced ++ unknown, @max_warnings)
  end

  # Every name a constant with at least one set cell fills, plain and per language.
  defp own_names(constants) do
    suffixes = [""] ++ Enum.map(Keys.suffixes(), &("." <> &1))

    for {name, cells} <- constants,
        Enum.any?(Map.values(cells), & &1),
        suffix <- suffixes,
        into: MapSet.new(),
        do: name <> suffix
  end

  defp not_filled(parts) do
    for {part, tree} <- Enum.sort(parts),
        filled_part?(part),
        texts = tree |> Xml.named("w:t") |> Enum.map(&Xml.text/1),
        opened(Enum.join(texts)) >
          Enum.sum(Enum.map(texts, &length(Regex.scan(@placeholder, &1)))),
        do: %{code: "placeholder_not_filled", name: nil, place: %{part: place(part)}}
  end

  defp opened(text), do: length(:binary.matches(text, "{{"))

  defp place("word/header" <> _), do: :header
  defp place("word/footer" <> _), do: :footer
  defp place(_), do: :document
end

defmodule Letflow.Documents.FormTemplate.RunJoin do
  @moduledoc false
  alias Letflow.Documents.FormTemplate.Xml
  @placeholder ~r/\{\{([a-z0-9_.]{1,64})\}\}/
  @markers ~w(w:proofErr w:bookmarkStart w:bookmarkEnd w:permStart w:permEnd)
  @bar "\uFFFC"

  def run(parts) do
    joined =
      Map.new(parts, fn
        {part, tree} when is_binary(tree) -> {part, tree}
        {part, tree} -> {part, walk(tree)}
      end)

    {:ok, joined}
  end

  # Every paragraph is joined, wherever it stands: the body, a table cell, a header, a footer
  # or a text box.
  defp walk(text) when is_binary(text), do: text

  defp walk({"w:p", attrs, children}) do
    {name, attrs, children} = paragraph({"w:p", attrs, children})
    {name, attrs, Enum.map(children, &walk/1)}
  end

  defp walk({name, attrs, children}), do: {name, attrs, Enum.map(children, &walk/1)}

  defp paragraph({name, attrs, children}) do
    texts = Enum.map(children, &piece/1)
    text = Enum.join(texts)
    matches = Regex.scan(@placeholder, text, return: :index)

    {_, segments} =
      Enum.reduce(Enum.with_index(texts), {0, []}, fn {t, i}, {offset, acc} ->
        {offset + byte_size(t), [{i, offset, offset + byte_size(t)} | acc]}
      end)

    ranges = matches |> ranges(Enum.reverse(segments)) |> merge_ranges()

    {name, attrs, join(children, ranges)}
  end

  # Both matches and segments are in byte order. Advance a cursor rather than
  # rescanning the entire paragraph for each placeholder in a large upload.
  defp ranges([], _segments), do: []

  defp ranges([[{start, size}, _] | matches], segments) do
    segments = Enum.drop_while(segments, fn {_, _, b} -> b <= start end)
    first = hd(segments)
    tail = Enum.drop_while(segments, fn {_, _, b} -> b < start + size end)
    [{elem(first, 0), elem(hd(tail), 0)} | ranges(matches, tail)]
  end

  defp whitespace?(text), do: Regex.match?(~r/^[ \t\r\n]*$/, text)
  defp piece(text) when is_binary(text), do: if(whitespace?(text), do: "", else: @bar)
  defp piece({"w:r", _, children}), do: children |> Enum.map(&run_piece/1) |> Enum.join()
  defp piece({n, _, _}) when n in @markers, do: ""
  defp piece(_), do: @bar
  defp run_piece({"w:t", _, _} = t), do: Xml.text(t)
  defp run_piece({"w:rPr", _, _}), do: ""
  defp run_piece({"w:tab", _, _}), do: "\t"
  defp run_piece({n, _, _}) when n in ["w:br", "w:cr"], do: "\n"
  defp run_piece(text) when is_binary(text), do: piece(text)
  defp run_piece(_), do: @bar

  defp merge_ranges(ranges) do
    Enum.reduce(ranges, [], fn {a, b}, acc ->
      case acc do
        [{x, y} | rest] when a <= y -> [{x, max(b, y)} | rest]
        _ -> [{a, b} | acc]
      end
    end)
    |> Enum.reverse()
  end

  defp join(children, ranges), do: join(children, ranges, 0)
  defp join(children, [], _base), do: children

  defp join(children, [{a, b} | ranges], base) do
    {before, rest} = Enum.split(children, a - base)
    {group, after_group} = Enum.split(rest, b - a + 1)
    runs = Enum.filter(group, fn n -> is_tuple(n) and elem(n, 0) == "w:r" end)
    first = hd(runs)
    properties = Xml.children(first, "w:rPr")

    content =
      Enum.flat_map(runs, fn {_, _, c} ->
        Enum.reject(c, fn n ->
          (is_tuple(n) and elem(n, 0) == "w:rPr") or (is_binary(n) and whitespace?(n))
        end)
      end)

    merged = merge_text(content)

    markers = Enum.filter(group, fn n -> is_tuple(n) and elem(n, 0) in @markers end)
    new = [{"w:r", elem(first, 1), properties ++ merged} | markers]
    before ++ new ++ join(after_group, ranges, b + 1)
  end

  defp merge_text([]), do: []

  defp merge_text([{"w:t", _, _} = first | rest]) do
    {texts, tail} = Enum.split_while(rest, fn n -> is_tuple(n) and elem(n, 0) == "w:t" end)

    node =
      if texts == [],
        do: first,
        else: {"w:t", [{"xml:space", "preserve"}], [Enum.map_join([first | texts], &Xml.text/1)]}

    [node | merge_text(tail)]
  end

  defp merge_text([node | rest]), do: [node | merge_text(rest)]
end

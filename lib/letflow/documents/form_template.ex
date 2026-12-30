defmodule Letflow.Documents.FormTemplate do
  @moduledoc """
  Pure company DOCX validation, starter generation and filling (decision 0089, S1/S2).

  A company's template accepts ANY content (owner direction of 27 Dec 2026): no name is
  required, a name may stand any number of times, and a name the form does not know is a
  warning of the upload and prints blank. The refusals that remain are the file-safety rules of
  D4. Every name is also offered as `name.kk` and `name.ru`.

  ZIP budgets apply to real inflated bytes. The sanitizer parses kept XML once;
  the warnings read that same tree. Package.write/1 is the only XML
  writer and wraps every text child as `{:characters, text}` before Saxy encoding:
  plain binary children would otherwise become raw XML (0056 T10).

  Placeholders are bare names in the body (table cells included), headers, footers and text
  boxes. Refusals contain fixed codes and structural positions, never company text.
  Storage and versions: `Letflow.Documents.OfficialFormTemplates` (S4a). Routes and permission:
  S4b (`Letflow.Routers.Documents`); preview: `preview/4` and the S4c route; printing: `OfficialFormTemplates.print_docx/5` (S3).
  """
  alias __MODULE__.{Check, Keys, Package, Sanitizer}
  alias Letflow.Documents.ShippedTemplate

  # The most placeholders one template may hold: a bound of the size of a print, not a rule of
  # its content.
  @max_placeholders 5_000

  @codes ~w(unknown_form too_large infected scan_unavailable not_docx zip_too_many_entries
    zip_bad_entry zip_inflated_too_large zip_ratio forbidden_part image_type image_too_large
    macro_enabled xml_unreadable doctype external_relationship unsupported_reference
    field_code tracked_change data_binding outdated_wording)a

  @type refusal :: %{
          code: atom(),
          rule: String.t(),
          place: map() | nil,
          name: String.t() | nil,
          category: atom() | nil
        }
  @type result :: %{bytes: binary(), sha256: String.t(), summary: map()}

  @spec refusal_codes() :: [atom()]
  def refusal_codes, do: @codes

  @spec limits() :: map()
  def limits do
    %{
      compressed: 1_048_576,
      inflated: 10_485_760,
      entries: 200,
      ratio: 100,
      image: 524_288,
      depth: 256,
      tags: 400_000,
      namespaces: 4_096,
      filled_bytes: 20_971_520,
      filled_nodes: 500_000,
      name: 64,
      refusals: 100,
      placeholders: @max_placeholders
    }
  end

  @doc "Validates an upload and returns only rewritten, verified bytes and a structure summary."
  @spec check(String.t(), binary(), keyword()) :: {:ok, result()} | {:error, [refusal()]}
  def check(form, bytes, opts \\ []) do
    with {:ok, clean, keys} <- verify(form, bytes, opts),
         {:ok, output} <- Package.write(clean.parts) do
      counts =
        Enum.frequencies_by(clean.names, fn {name, _} ->
          if String.starts_with?(name, "legal."), do: :legal, else: :data
        end)

      summary =
        clean.summary
        |> Map.put(:placeholders, Map.merge(%{legal: 0, data: 0}, counts))
        |> Map.put(
          :warnings,
          Check.warnings(clean.parts, clean.names, keys, Keyword.get(opts, :constants, %{}))
        )

      {:ok,
       %{
         bytes: output,
         sha256: :crypto.hash(:sha256, output) |> Base.encode16(case: :lower),
         summary: summary
       }}
    end
  end

  @doc "Builds a language-free, checked starter from the shipped layout."
  @spec starter(String.t(), keyword()) :: {:ok, binary()} | {:error, [refusal()]}
  def starter(form, opts \\ []), do: __MODULE__.Starter.build(form, opts)

  @doc """
  Fills a re-verified company template with catalog text and plain data values.

  `lang` is a language the FORM supports (`FormTemplate.Keys.languages/3`: the languages its own
  catalog texts exist in): the platform's own words come from the catalog in that language, the
  company's own text prints as typed, in every language. A language the form has no text for is
  refused with `{:error, :lang_not_supported}` and no bytes. `opts[:localize]` (`lang -> data`)
  builds the values of `name.kk` and `name.ru` from the same source as `data`, and
  `opts[:constants]` holds the company's constants (`TemplateConstants.for_print/1`).
  """
  @spec fill(String.t(), binary(), map(), String.t(), keyword()) ::
          {:ok, binary()} | {:error, term()}
  def fill(form, bytes, data, lang, opts \\ []) do
    case Keys.languages(form, opts, data) do
      :error ->
        error(:unknown_form, "D3")

      {:ok, langs} ->
        if lang in langs do
          with {:ok, clean, keys} <- verify(form, bytes, opts) do
            __MODULE__.Filler.fill(form, clean.parts, keys, data, lang, opts)
          end
        else
          {:error, :lang_not_supported}
        end
    end
  end

  @doc "Fills a stored template with the synthetic sample of its form (0089 D3); no tenant data."
  @spec preview(String.t(), binary(), String.t(), keyword()) :: {:ok, binary()} | {:error, term()}
  def preview(form, bytes, lang, opts \\ []) do
    case __MODULE__.Sample.data(form) do
      {:ok, data} -> fill(form, bytes, data, lang, opts)
      :error -> error(:unknown_form, "D3")
    end
  end

  defp verify(form, bytes, opts) do
    case Keys.for_form(form) do
      :error ->
        error(:unknown_form, "D3")

      {:ok, keys} ->
        with :ok <- Package.size(bytes),
             :ok <-
               Sanitizer.scan(
                 bytes,
                 "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
                 opts
               ),
             {:ok, parts} <- Package.read(bytes),
             {:ok, clean} <- Sanitizer.run(parts, opts),
             names = Check.names(clean.parts),
             :ok <- bounded(names),
             :ok <- wording(form, names) do
          {:ok, Map.put(clean, :names, names), keys}
        end
    end
  end

  # A shipped Word template carries its own wording and has no `legal.*` name (T-5358). A company
  # copy made from the form's old layout names such wording that no longer exists, so it is
  # outdated: the shipped file prints instead and the copy cannot be activated.
  defp wording(form, names) do
    if ShippedTemplate.form?(form) and
         Enum.any?(names, fn {name, _} -> String.starts_with?(name, "legal.") end),
       do: error(:outdated_wording, "D3"),
       else: :ok
  end

  defp bounded(names) do
    if length(names) > @max_placeholders, do: error(:too_large), else: :ok
  end

  @doc false
  def error(code, rule \\ "D4", place \\ nil, name \\ nil, category \\ nil),
    do: {:error, [%{code: code, rule: rule, place: place, name: name, category: category}]}
end

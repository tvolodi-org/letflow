defmodule Letflow.Documents.PrintLanguages do
  @moduledoc """
  Which languages of one form come out of ONE and the same file (T-5464, the follow-up of T-5358).

  A paper that holds both languages is the same paper whatever language the caller asks
  for: the shipped labour contract is one Word file with a Kazakh and a Russian column
  (T-5358), and a company's own copy of it is one file too (the row of the locale
  `default`). The print of such a form asks no language; the screen says in one line that
  the paper is in Kazakh and in Russian.

  A form that prints a file per language changes with the language: the standard layouts
  of the official forms, and a company's own copies per language (`ru` and `kk` apart).
  The language stays asked there.

  The company's own copy of both languages (`default`) of a LAYOUT form is not one paper:
  that copy is the language-free starter, and the print fills it in the asked language
  (the platform's own words come from the catalog in that language,
  `Letflow.Documents.FormTemplate.fill/5`). The paper changes with the language there
  too, so the language stays asked.

  The answer is the list of the languages that share one file: all the languages of the
  form when the paper is the same whatever the language, an empty list when it is not.
  The server says it, so a screen never carries a list of form names.
  """

  alias Letflow.Documents.{FormPrint, OfficialFormTemplates, ShippedTemplate}

  @doc """
  The languages of every form that share one file: `%{form => [language]}`.

  `prefix` is the tenant schema (nil for no tenant: no company's own copy, so the
  shipped file or the standard layout). `forms` are the forms of the answer, `locales`
  the languages every one of them prints in.
  """
  @spec capabilities(String.t() | nil, [String.t()], [String.t()]) :: %{
          String.t() => [String.t()]
        }
  def capabilities(prefix, forms, locales) do
    rows = active_rows(prefix, forms)

    Map.new(forms, fn form -> {form, shared(form, locales, rows)} end)
  end

  @doc """
  The languages of `form` that share one file: all of them when the paper does not change
  with the language, an empty list when it does.

  `rows` is the active copy of the company per form and locale
  (`OfficialFormTemplates.active_rows/2`).
  """
  @spec shared(String.t(), [String.t()], %{String.t() => %{String.t() => term()}}) :: [String.t()]
  def shared(form, locales, rows) do
    locales = Enum.uniq(locales)

    case locales do
      [] ->
        []

      [_ | _] = langs ->
        keys = Enum.map(langs, &file_key(form, &1, rows))
        if Enum.uniq(keys) == [hd(keys)], do: langs, else: []
    end
  end

  # The file a print of `form` in `locale` comes out of. The company's own copy of that
  # language first, then the company's own copy of both languages (`default`), then the
  # shipped file (one file for every language of the form) or the standard layout (one
  # file per language).
  defp file_key(form, locale, rows) do
    of_form = Map.get(rows, form, %{})

    case Map.get(of_form, locale) do
      nil -> default_key(form, locale, Map.get(of_form, "default"))
      id -> {:own, id}
    end
  end

  # The company's own copy of both languages (`default`). For a SHIPPED form the file holds
  # the Kazakh and the Russian column already, so it is one paper for every language. For
  # a LAYOUT form the file is the language-free starter and the print fills it in the
  # asked language, so the paper changes with the language: the language stays asked.
  defp default_key(form, locale, nil), do: platform_key(form, locale)

  defp default_key(form, locale, id) do
    if ShippedTemplate.form?(form) do
      {:own, id}
    else
      {:own_filled, id, locale}
    end
  end

  defp platform_key(form, locale) do
    if ShippedTemplate.form?(form) do
      {:shipped, form}
    else
      {:standard, form, locale}
    end
  end

  defp active_rows(nil, _forms), do: %{}

  defp active_rows(prefix, forms) do
    OfficialFormTemplates.active_rows(prefix, forms)
  end

  @doc """
  The forms the platform prints: the layouts of `priv/print_forms` and the shipped Word
  files (`priv/print_templates`).
  """
  @spec forms() :: [String.t()]
  def forms, do: FormPrint.forms()
end

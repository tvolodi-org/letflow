defmodule Letflow.Documents.CompanyFacts do
  @moduledoc """
  The facts of a company record that an official form may print beside its name and BIN: the
  legal address, the country and post code, the bank, its BIK and account and the contact e-mail
  (owner direction of 27 Dec 2026, T-5357, T-5364). This module supplies the values, so it also
  names them (`names/0`): no layout file lists them.

  `of/3` reads them from a company record a print builder already holds. `add/2` is the one path
  of every other official form: it finds the company by the BIN the data carries (two active
  companies of a tenant never share one, D-065) and adds what the data does not already hold.
  A blank or unknown BIN adds nothing. A fact the record does not hold is an empty text: nothing
  is invented. None of these facts is personal data.

  ## The two languages

  The record holds the full name and the legal address once in each language beside the single
  value. They are carried under `"localized"` (`"kk"` / `"ru"` => name => value), which only the
  `.kk` / `.ru` forms of a company's own template read: a language without its own value keeps the
  single one, and `{{name}}` without a suffix always prints the single value.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Dictionaries
  alias Letflow.Entities.Record.Latest
  alias Letflow.Repo

  @company "org_legal_entity"
  @languages ["kk", "ru"]
  @names ~w(company_legal_address company_country company_post_code company_bank_name
            company_bank_bik company_bank_account company_email)

  @doc "The template names of the facts this module supplies."
  @spec names() :: [String.t()]
  def names, do: @names

  @doc """
  The template values of a company record (string keys); blank for what it does not hold.
  `lang` is the language of the print, for the name of the country.
  """
  @spec of(String.t(), map(), String.t()) :: map()
  def of(prefix, record, lang \\ "ru") when is_binary(prefix) and is_map(record) do
    countries = country_names(prefix, record["country"])

    %{
      "company_legal_address" => text(record["legal_address"]),
      "company_country" => country(countries, record["country"], lang),
      "company_post_code" => text(record["post_code"]),
      "company_bank_name" => text(record["bank_name"]),
      "company_bank_bik" => text(record["bank_bik"]),
      "company_bank_account" => text(record["bank_account"]),
      "company_email" => text(record["contact_email"]),
      "localized" =>
        Map.new(@languages, fn code ->
          {code, localized(record, countries, code)}
        end)
    }
  end

  @doc """
  `data` with the facts of the company its `org_bin` names, without overwriting a value. `lang`
  is the language of the data, for the name of the country.
  """
  @spec add(String.t(), map(), String.t()) :: map()
  def add(prefix, %{"org_bin" => bin} = data, lang)
      when is_binary(prefix) and is_binary(bin) and bin != "" do
    case by_bin(prefix, bin) do
      nil -> data
      record -> Map.merge(of(prefix, record, lang), data)
    end
  end

  def add(_prefix, data, _lang), do: data

  # Only what the record holds in the language: the others keep the single value of the data.
  defp localized(record, countries, code) do
    %{
      "org_name" => text(record["name_" <> code]),
      "company_legal_address" => text(record["legal_address_" <> code]),
      "company_country" => country(countries, record["country"], code)
    }
    |> Enum.reject(fn {_name, value} -> value == "" end)
    |> Map.new()
  end

  # The names of the country's dictionary value; none for a text no dictionary holds.
  defp country_names(prefix, code) when is_binary(code) and code != "" do
    case Dictionaries.get(prefix, "countries", code) do
      {:ok, value} -> value.names
      _ -> %{}
    end
  end

  defp country_names(_prefix, _code), do: %{}

  defp country(names, code, lang),
    do: names[lang] || names["ru"] || names["en"] || text(code)

  # The active company of the BIN; a retired one when no active company has it.
  defp by_bin(prefix, bin) do
    q =
      from(r in Latest,
        where:
          r.entity_type == @company and not r.deleted and
            fragment("?->>'bin' = ?", r.field_values, ^bin),
        order_by: [desc: fragment("?->>'active'", r.field_values), asc: r.record_id],
        limit: 1,
        select: r.field_values
      )

    Repo.one(q, prefix: prefix)
  end

  defp text(value) when is_binary(value), do: value
  defp text(_), do: ""
end

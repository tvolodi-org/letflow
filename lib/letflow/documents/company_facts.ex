defmodule Letflow.Documents.CompanyFacts do
  @moduledoc """
  The facts of a company record that an official form may print beside its name and BIN: the
  legal address, the bank and its account, the contact e-mail (owner direction of 27 Dec 2026).

  `of/1` reads them from a company record a print builder already holds. `add/2` is the one path
  of every other official form: it finds the company by the BIN the data carries (two active
  companies of a tenant never share one, D-065) and adds what the data does not already hold.
  A blank or unknown BIN adds nothing. A fact the record does not hold is an empty text: nothing
  is invented. None of these facts is personal data.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.Record.Latest
  alias Letflow.Repo

  @company "org_legal_entity"

  @doc "The template values of a company record (string keys); blank for what it does not hold."
  @spec of(map()) :: map()
  def of(record) when is_map(record) do
    %{
      "company_legal_address" => text(record["legal_address"]),
      "company_bank_name" => text(record["bank_name"]),
      "company_bank_account" => text(record["bank_account"]),
      "company_email" => text(record["contact_email"])
    }
  end

  @doc "`data` with the facts of the company its `org_bin` names, without overwriting a value."
  @spec add(String.t(), map()) :: map()
  def add(prefix, %{"org_bin" => bin} = data)
      when is_binary(prefix) and is_binary(bin) and bin != "" do
    Map.merge(of(by_bin(prefix, bin)), data)
  end

  def add(_prefix, data), do: data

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

    Repo.one(q, prefix: prefix) || %{}
  end

  defp text(value) when is_binary(value), do: value
  defp text(_), do: ""
end

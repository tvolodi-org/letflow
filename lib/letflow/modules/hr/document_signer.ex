defmodule Letflow.Modules.Hr.DocumentSigner do
  @moduledoc """
  T-5366 (design T-5361 part a, screen 2): the signer of one HR document -- the contract, the
  order and the dismissal notice.

    * the CHOICES of a date are the signer periods of the company that cover it, and every power
      of attorney that started before it (an expired one stays selectable, with a warning); the
      other periods of the company come along so a signer already chosen can still be shown;
    * the DEFAULT is the author of the document when they are on the list for the date, else the
      main signer; an expired power of attorney is never the default, a person chooses it;
    * a signer the user CHOSE is never exchanged: a period that does not cover the date (ended or
      not begun) keeps the person, is stored and printed, and is warned about (`warning/4`); only a
      chosen period that is no period of this company any more falls back to the default;
    * a contract register row of the card form that stored "no signer" follows the list again (the
      field shows the default, so the print gives it too);
    * a DRAFT follows the list (the document holds at most the chosen `signer_id`); the APPROVAL
      stores the signer and the printed values as `signer_snapshot`, so a reprint gives the same
      text;
    * a document approved before this change holds no snapshot and prints by date: the name and
      the position of the main signer, as before.

  `prefix` comes from the authenticated tenant on the server side only (INV-1).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.Record.Latest
  alias Letflow.Modules.Hr.PrintValues
  alias Letflow.Modules.Hr.Signers
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @snapshot_keys ~w(name title title_kk basis basis_number basis_date valid_to preamble_kk
                    preamble_ru valid_from)
  # A document in one of these states is not approved yet: it follows the list.
  @open_states [nil, "draft", "executed"]

  @doc "The names of the signer a company's own template may use."
  @spec names() :: [String.t()]
  def names, do: ~w(signer_name signer_position signer_preamble signer_basis)

  @doc "The legal company of the first of the cards that has one, or `nil`."
  @spec company_of(String.t(), [term()]) :: map() | nil
  def company_of(prefix, card_ids) when is_binary(prefix) and is_list(card_ids) do
    Enum.find_value(card_ids, fn id ->
      with {:ok, card} <- ReadApi.lookup(prefix, id, ["hr_employee_card"]),
           {:ok, employee} <-
             ReadApi.lookup(prefix, card["org_employee_id"], ["org_employee"]),
           {:ok, unit} <- ReadApi.lookup(prefix, employee["org_unit_id"], ["org_unit"]),
           {:ok, company} <-
             ReadApi.lookup(prefix, unit["legal_entity_id"], ["org_legal_entity"]) do
        company
      else
        _ -> nil
      end
    end)
  end

  @doc """
  The `signer_id` of a document body: empty, or a signer period of the company of the first of the
  document's cards (of this tenant when no card names a company yet).
  """
  @spec check(String.t(), term(), [term()]) :: :ok | {:error, {:field_invalid, String.t()}}
  def check(_prefix, value, _card_ids) when value in [nil, ""], do: :ok

  def check(prefix, value, card_ids) do
    with {:ok, signer} <- Signers.get(prefix, value),
         company = company_of(prefix, card_ids),
         true <- is_nil(company) or signer["legal_entity_id"] == company["record_id"] do
      :ok
    else
      _ -> {:error, {:field_invalid, "signer_id"}}
    end
  end

  @doc """
  The signers a document of `company_id` dated `date` may name and the default of them. `author`
  is the user id of the person who creates the document.
  """
  @spec choices(String.t(), term(), term(), term()) :: map()
  def choices(prefix, company_id, date, author) do
    iso = iso(date)
    rows = periods(prefix, company_id)

    {items, others} =
      rows
      |> Enum.sort_by(&{not &1["main"], &1["name"], &1["record_id"]})
      |> Enum.map(&Map.put(&1, "expired", expired?(&1, iso)))
      |> Enum.split_with(&choice?(&1, iso))

    %{
      "items" => items,
      "others" => others,
      "default_id" => default_row(prefix, company_id, iso, items, author)["record_id"],
      "main_id" => main_id(prefix, company_id, iso)
    }
  end

  @doc "The name of the signer period `signer_id` of this tenant, or `nil`."
  @spec name_of(String.t(), term()) :: String.t() | nil
  def name_of(prefix, signer_id) do
    case Signers.get(prefix, signer_id) do
      {:ok, signer} -> signer["name"]
      _ -> nil
    end
  end

  @doc """
  A document view with `signer_name`, the name of the signer it stores, so a screen can show it
  without reading the signer list. A view without a signer is unchanged.
  """
  @spec with_name(String.t(), map()) :: map()
  def with_name(prefix, view) do
    name =
      case view do
        %{"signer_snapshot" => %{"name" => stored}} -> stored
        %{"signer_id" => id} when is_binary(id) -> name_of(prefix, id)
        _ -> nil
      end

    if name, do: Map.put(view, "signer_name", name), else: view
  end

  @doc """
  What the print of a document warns about its signer: `[]`, or `"period"` when the signer's period
  does not cover the date, followed by `"expired=<date>"` when a power of attorney ran out.
  """
  @spec warnings(String.t(), term(), term(), map() | nil) :: [String.t()]
  def warnings(prefix, company_id, date, document) do
    iso = iso(date)
    row = resolve(prefix, company_id, iso, document || %{}) || %{}
    from = row["valid_from"]
    to = row["valid_to"]

    ended = is_binary(iso) and is_binary(to) and to != "" and to < iso
    early = is_binary(iso) and is_binary(from) and from > iso

    if(ended or early, do: ["period"], else: []) ++
      if(ended and row["basis"] == "power_of_attorney", do: ["expired=" <> to], else: [])
  end

  # The main signer of the date (the signer a document without a stored signer prints).
  defp main_id(prefix, company_id, iso) do
    case iso && Signers.signer_on(prefix, company_id, iso) do
      {:ok, period} -> period["record_id"]
      _ -> nil
    end
  end

  @doc "The values an approval stores on the document."
  @spec snapshot(String.t(), term(), term(), map()) :: map()
  def snapshot(prefix, company_id, date, document) do
    case chosen(prefix, company_id, iso(date), document) do
      nil ->
        %{"none" => true}

      row ->
        row
        |> Map.take(@snapshot_keys)
        |> Map.reject(fn {_, v} -> v in [nil, ""] end)
        |> Map.put("signer_id", row["record_id"])
    end
  end

  @doc """
  The printed values of the signer of a document in the language of the print: `name`, `title`,
  `preamble` and `basis` (empty when the company has no signer). `nil` as the document means no
  document at all.
  """
  @spec printed(String.t(), term(), term(), map() | nil, String.t()) :: map()
  def printed(prefix, company_id, date, document, lang) do
    values(resolve(prefix, company_id, iso(date), document || %{}), lang)
  end

  # The stored values first; else a document that is not approved yet follows the list, and one
  # approved before this change prints by date with the name and the position only.
  # A register row of the card form that stored "no signer" is not fixed: the form shows the
  # default of the list, so the print gives it too.
  defp resolve(
         prefix,
         company,
         iso,
         %{"signer_snapshot" => %{"none" => true}, "source" => "card"} = row
       ),
       do: chosen(prefix, company, iso, row)

  defp resolve(_prefix, _company, _iso, %{"signer_snapshot" => %{} = stored}), do: stored

  defp resolve(prefix, company, iso, document) do
    if document["state"] in @open_states do
      chosen(prefix, company, iso, document)
    else
      case iso && Signers.signer_on(prefix, company, iso) do
        {:ok, period} -> Map.take(period, ~w(name title))
        _ -> nil
      end
    end
  end

  defp chosen(prefix, company, iso, document) do
    rows = periods(prefix, company)

    # the chosen period, whether or not it covers the date
    case Enum.find(rows, &(&1["record_id"] == document["signer_id"])) do
      nil -> default_row(prefix, company, iso, rows, document["drafted_by"])
      row -> row
    end
  end

  # The author when they are on the list for the date, else the main signer of the date.
  defp default_row(_prefix, _company, nil, _rows, _author), do: nil

  defp default_row(prefix, company, iso, rows, author) do
    active = Enum.filter(rows, &(choice?(&1, iso) and not expired?(&1, iso)))
    own = if is_binary(author), do: own_rows(prefix, active, author), else: []

    case Enum.sort_by(own, &{not &1["main"], &1["valid_from"]}) do
      [row | _] ->
        row

      [] ->
        case Signers.signer_on(prefix, company, iso) do
          {:ok, main} -> Enum.find(active, &(&1["record_id"] == main["record_id"]))
          _ -> nil
        end
    end
  end

  # The periods of the author: the card of the period names the org employee, the org employee the
  # login.
  defp own_rows(prefix, rows, author) do
    Enum.filter(rows, fn row ->
      with card_id when is_binary(card_id) <- row["employee_id"],
           {:ok, card} <- ReadApi.lookup(prefix, card_id, ["hr_employee_card"]),
           {:ok, employee} <-
             ReadApi.lookup(prefix, card["org_employee_id"], ["org_employee"]) do
        employee["user_id"] == author
      else
        _ -> false
      end
    end)
  end

  defp periods(prefix, company_id) when is_binary(company_id) do
    query =
      from(r in Latest,
        where:
          r.entity_type == "hr_company_signer" and not r.deleted and
            fragment("?->>'legal_entity_id' = ?", r.field_values, ^company_id)
      )

    query
    |> Repo.all(prefix: prefix)
    |> Enum.map(&Signers.view/1)
  end

  defp periods(_prefix, _company_id), do: []

  # On the list for the date: started, and not ended -- or ended by the term of a power of
  # attorney, which stays selectable.
  defp choice?(_row, nil), do: false

  defp choice?(row, iso) do
    is_binary(row["valid_from"]) and row["valid_from"] <= iso and
      (row["valid_to"] in [nil, ""] or row["valid_to"] >= iso or
         row["basis"] == "power_of_attorney")
  end

  defp expired?(%{"basis" => "power_of_attorney", "valid_to" => to}, iso)
       when is_binary(to) and to != "" and is_binary(iso),
       do: to < iso

  defp expired?(_row, _iso), do: false

  defp values(row, lang) do
    row = row || %{}

    title =
      case lang == "kk" && row["title_kk"] do
        kk when is_binary(kk) and kk != "" -> kk
        _ -> row["title"]
      end

    %{
      "name" => PrintValues.text(row["name"]),
      "title" => PrintValues.text(title),
      "preamble" => PrintValues.text(row["preamble_" <> if(lang == "kk", do: "kk", else: "ru")]),
      "basis" => basis_words(row, lang)
    }
  end

  defp basis_words(%{"basis" => "charter"}, lang),
    do: PrintValues.word_of("hr_signer.basis_charter", lang)

  defp basis_words(%{"basis" => "power_of_attorney"} = row, lang) do
    "hr_signer.basis_power_of_attorney"
    |> PrintValues.word_of(lang)
    |> String.replace("<number>", PrintValues.text(row["basis_number"]))
    |> String.replace("<date>", PrintValues.date_words(row["basis_date"], lang))
  end

  defp basis_words(_row, _lang), do: ""

  defp iso(%Date{} = date), do: Date.to_iso8601(date)

  defp iso(value) when is_binary(value) and byte_size(value) <= 10 do
    case Date.from_iso8601(value) do
      {:ok, _} -> value
      _ -> nil
    end
  end

  defp iso(_), do: nil
end

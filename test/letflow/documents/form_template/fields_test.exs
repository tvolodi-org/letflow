defmodule Letflow.Documents.FormTemplate.FieldsTest do
  @moduledoc "T-4258 F-1..F-4, F-6, F-7: the field picker list of the print-template editor."
  use ExUnit.Case, async: true

  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.FormTemplate
  alias Letflow.Documents.FormTemplate.Fields
  alias Letflow.Documents.FormTemplate.Keys

  defp names(form) do
    {:ok, %{groups: groups}} = Fields.catalog(form)
    for g <- groups, e <- g.entries, do: e.name
  end

  test "F-1 for every form the names equal the closed vocabulary minus the logo" do
    for form <- FormPrint.forms() do
      {:ok, keys} = Keys.for_form(form)
      all = keys.data ++ keys.extra ++ keys.legal
      expected = MapSet.new(Enum.reject(all, &(&1 == keys.logo)))
      listed = names(form)
      assert MapSet.new(listed) == expected, form
      assert length(listed) == length(Enum.uniq(listed)), form
    end
  end

  test "F-2 z2 has a company group, a table group, a total and locked legal text" do
    {:ok, %{groups: groups}} = Fields.catalog("z2")
    company = Enum.find(groups, &(&1.group == :company))

    assert Enum.map(company.entries, & &1.name) ==
             ["org_name", "org_bin"] ++ Letflow.Documents.CompanyFacts.names()

    assert Enum.any?(groups, &(&1.group == :table and &1.table == 1))
    assert Enum.any?(groups, &(&1.group == :total))
    legal = Enum.find(groups, &(&1.group == :legal))
    assert Enum.all?(legal.entries, &(&1.localized == ["{{#{&1.name}.kk}}", "{{#{&1.name}.ru}}"]))
    company_entry = hd(company.entries)
    assert company_entry.placeholder == "{{org_name}}"
  end

  test "F-3 the logo is never listed" do
    for form <- FormPrint.forms(), do: refute("tenant.logo" in names(form))
  end

  test "F-4 an unknown form is an error" do
    assert Fields.catalog("nope") == :error
    assert Fields.catalog(nil) == :error
  end

  test "F-6 every caption is nil or carries ru and kk text" do
    for form <- FormPrint.forms() do
      {:ok, %{groups: groups}} = Fields.catalog(form)

      for g <- groups, e <- g.entries do
        assert e.caption == nil or (is_binary(e.caption.ru) and is_binary(e.caption.kk))
      end
    end
  end

  test "T-5357 every extra name has a ru and kk caption and is listed once" do
    {:ok, %{groups: groups}} = Fields.catalog("hr_contract")
    entries = for g <- groups, e <- g.entries, do: {e.name, e}

    for name <- ~w(company_bank_account employee_personal_email term_words renewal_end_date) do
      assert [{^name, %{caption: %{ru: ru, kk: kk}}}] =
               Enum.filter(entries, &(elem(&1, 0) == name))

      assert ru != "" and kk != ""
    end
  end

  test "T-5364 hr_contract lists company, employee, document and signature groups in order" do
    {:ok, %{groups: groups}} = Fields.catalog("hr_contract")
    # a shipped Word file holds its own wording: no locked legal text to type (T-5358)
    assert [:company, :employee, :document, :signature] = Enum.map(groups, & &1.group)

    for g <- groups, e <- g.entries do
      assert e.caption != nil, e.name
    end

    employee = Enum.find(groups, &(&1.group == :employee))
    assert "iin" in Enum.map(employee.entries, & &1.name)
    assert "employee_bank_bik" in Enum.map(employee.entries, & &1.name)
  end

  test "T-5364 a form no module supplies personal facts for offers no employee names" do
    refute Enum.any?(names("z2"), &String.starts_with?(&1, "employee_"))
  end

  test "F-7 every name of the starter is a picker name" do
    {:ok, bytes} = FormTemplate.starter("z1")
    {:ok, files} = :zip.unzip(bytes, [:memory])
    xml = for {~c"word/document.xml", x} <- files, into: "", do: x
    used = Regex.scan(~r/\{\{([^}]+)\}\}/, xml) |> Enum.map(&List.last/1) |> Enum.uniq()
    assert used != []
    assert Enum.all?(used, &(&1 in names("z1")))
  end
end

defmodule Letflow.Modules.Hr.PrintTest do
  @moduledoc """
  T-4437 (HR slice H3, build task B6): the three KZ default print templates of the hiring -- the
  hiring order, the hiring application and the tax-deduction statement -- and their empty print.

  The kk wording of the three forms is our own text, not the Ministry's (A-25), so it carries the
  status `machine_draft` and the kk output carries the draft notice of the catalog. The wording of
  the nine deduction lines is not in this repository (the card type says so), so the default
  template names the lines by their number.

  The tax-deduction statement carries the lines of the attached documents (the employee writes the
  documents on them), and the signature line of the application carries the name of the applicant
  alone: the applicant does not hold the wished position yet.

  T-4438 (HR slice H3, build task B7) adds the two forms of the card that the order and the
  application do not carry: the labour contract and the personal sheet.
  """
  use ExUnit.Case, async: true

  alias Letflow.CountryPack
  alias Letflow.Documents.FormPrint
  alias Letflow.Modules.Hr.CardPrint
  alias Letflow.Modules.Hr.OrderKinds
  alias Letflow.Modules.Hr.OrderPrint

  @forms ["hr_order_hire", "hr_app_hire", "hr_tax_ded", "hr_contract", "hr_pers_sheet"]

  defp docx_text(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {n, _} -> n == ~c"word/document.xml" end)
    xml
  end

  test "P-1: the three forms are shipped layouts that pass the check of the platform" do
    for form <- @forms do
      assert {:ok, layout} = FormPrint.layout(form)
      assert :ok = FormPrint.validate_layout(layout, FormPrint.catalog())
    end
  end

  test "P-2: the three forms are the KZ defaults, so a tenant may copy them" do
    kz = CountryPack.print_forms("KZ")

    for form <- @forms, do: assert(form in kz)
  end

  test "P-3: the hiring order prints the form of its kind, and the empty order prints it blank" do
    assert OrderKinds.print_form("hiring") == {:ok, "hr_order_hire"}
    assert OrderPrint.empty_data("hiring") == {:ok, "hr_order_hire", %{}}
  end

  test "P-4: the empty print of every form builds a pdf and a docx" do
    for form <- @forms do
      assert {:ok, pdf} = FormPrint.build(form, %{}, "ru", :pdf)
      assert byte_size(pdf) > 0
      assert {:ok, docx} = FormPrint.build(form, %{}, "ru", :docx)
      assert byte_size(docx) > 0
    end
  end

  test "P-5: the empty print carries no employee data and no number" do
    # the data of a filled print: the empty print must carry NONE of it (so the refutes below
    # can fail: the same values DO print in the filled build). The personal sheet carries the
    # name fields of the card, the other forms the whole name of the employee.
    data = %{
      "employee" => "Иванов Иван Иванович",
      "surname" => "Иванов",
      "name" => "Иван",
      "patronymic" => "Иванович",
      "org_name" => "ООО «Ромашка»",
      "org_bin" => "123456789012",
      "iin" => "900203300123",
      "citizen" => "Гражданин",
      "number" => "№ 01-Л/С"
    }

    for form <- @forms do
      {:ok, filled} = FormPrint.build(form, data, "ru", :docx)
      assert docx_text(filled) =~ "Иванов"

      {:ok, docx} = FormPrint.build(form, %{}, "ru", :docx)
      text = docx_text(docx)

      refute text =~ "Иванов"
      refute text =~ "Гражданин"
      refute text =~ "Ромашка"
      refute text =~ "900203300123"
      refute text =~ "№ 01-Л/С"
    end
  end

  test "P-6: the kk output carries the draft notice of the machine draft wording" do
    {:ok, docx} = FormPrint.build("hr_order_hire", %{}, "kk", :docx)

    assert docx_text(docx) =~ "Машиналық аударма"
  end

  test "P-7: the card prints are the forms of the card documents" do
    # T-4459 (H5-4) adds the leave application as the third card document; the list is sorted
    # (the moduledoc of the module).
    assert CardPrint.forms() == [
             "hr_app_dismissal",
             "hr_app_hire",
             "hr_app_leave",
             "hr_contract",
             "hr_notice_dismissal",
             "hr_pers_sheet",
             "hr_tax_ded"
           ]

    assert CardPrint.empty_data("hr_app_hire") == {:ok, "hr_app_hire", %{}}
    assert CardPrint.empty_data("hr_app_leave") == {:ok, "hr_app_leave", %{}}
    assert CardPrint.empty_data("hr_order_hire") == {:error, :invalid_form}

    # the empty statement carries no data of a card, but the nine boxes of the deduction lines
    # (the box belongs to the form: the employee ticks it by hand)
    assert {:ok, "hr_tax_ded", data} = CardPrint.empty_data("hr_tax_ded")

    assert map_size(data) == 9

    for n <- 1..9 do
      assert data["tax_deduction_" <> Integer.to_string(n)] == "☐"
    end
  end

  test "P-8: the tax-deduction statement carries the lines of the attached documents" do
    {:ok, docx} = FormPrint.build("hr_tax_ded", %{}, "ru", :docx)
    xml = docx_text(docx)

    # the heading of the section and the ruled lines the employee writes the documents on
    # (design section 6, "attached documents lines")
    assert xml =~ "Прилагаемые документы"
    assert length(Regex.scan(~r/_{20,}/, xml)) == 2
  end

  test "P-9: the signature line of the application carries the name of the applicant alone" do
    {:ok, layout} = FormPrint.layout("hr_app_hire")
    [signature] = Enum.filter(layout["blocks"], &(&1["type"] == "signature_table"))

    # the applicant does not hold the wished position yet: no position stands under the line
    assert signature["parts"] == ["name"]
  end

  # T-4438 (H3 B7): the labour contract and the personal sheet.
  test "P-10: the empty print of the two forms of the card carries no data" do
    assert CardPrint.empty_data("hr_contract") == {:ok, "hr_contract", %{}}
    assert CardPrint.empty_data("hr_pers_sheet") == {:ok, "hr_pers_sheet", %{}}

    # the empty print of both forms builds a pdf and a docx, and the empty contract carries
    # neither a number nor an employee (design 5.1)
    for form <- ["hr_contract", "hr_pers_sheet"] do
      assert {:ok, pdf} = FormPrint.build(form, %{}, "ru", :pdf)
      assert byte_size(pdf) > 0
      assert {:ok, docx} = FormPrint.build(form, %{}, "ru", :docx)
      assert byte_size(docx) > 0

      text = docx_text(docx)
      refute text =~ "Иванов"
      refute text =~ "900203300123"
      refute text =~ "№ 01"
    end
  end

  test "P-11: the contract carries its sections and the signatures of both sides" do
    {:ok, layout} = FormPrint.layout("hr_contract")

    # the title of the form and the sections of the contract (the design, section 6)
    assert Enum.any?(layout["blocks"], &(&1["type"] == "title"))
    assert Enum.any?(layout["blocks"], &(&1["type"] == "text"))

    # the eleven sections of the owner's reference contract, in the order of the file
    # (REQ-960 slice 1), each with its clauses
    titles =
      layout["blocks"]
      |> Enum.filter(&(&1["type"] == "title"))
      |> Enum.map(& &1["label"])

    assert "hr_contract.title" in titles

    assert Enum.filter(titles, &String.starts_with?(&1, "hr_contract.section_")) ==
             Enum.map(1..11, &"hr_contract.section_#{&1}_title")

    # the sections of the contract are named by the layout, not by the data
    clauses =
      layout["blocks"]
      |> Enum.filter(&(&1["type"] == "text"))
      |> Enum.map(& &1["label"])

    assert "hr_contract.clause_1_1" in clauses
    assert "hr_contract.clause_10_6" in clauses

    # the standalone probation section of the print is gone: the probation is the clause 1.5
    # of the file
    refute "hr_contract.section6_probation" in clauses

    # both sides sign: the employee and the employer (the director of the company)
    signatures = Enum.filter(layout["blocks"], &(&1["type"] == "signature_table"))
    assert length(signatures) == 2
    assert Enum.map(signatures, & &1["key"]) == ["employee", "employer"]
  end

  test "P-12: the personal sheet carries the fields of the card" do
    {:ok, layout} = FormPrint.layout("hr_pers_sheet")

    keys =
      layout["blocks"]
      |> Enum.filter(&(&1["type"] == "field"))
      |> Enum.map(& &1["key"])

    # the fields of the card (the entities page 1.2) and the personnel number of the employee
    for key <- ~w(personnel_number surname name patronymic gender birth_date birth_place
                   citizenship id_doc_kind id_doc_number id_doc_issuer id_doc_issue_date iin
                   registration_address residence_address family_data education pensioner
                   disability position unit status) do
      assert key in keys, key
    end
  end
end

Code.require_file("../stock/count_print_probe.exs", __DIR__)

defmodule Letflow.Modules.Assets.DocumentPrintTest do
  @moduledoc """
  T-4734: the four asset acts (commission, change of holder, hand over, write-off) print through
  the platform print engine `Letflow.Documents.FormPrint` and the shipped layout of the act
  (`priv/print_forms/asset_act_<kind>.json`). No database.

  The golden of the test is the text the CODE-BUILT layout printed before T-4734
  (`lib/letflow/modules/assets/document_print.ex`, gone since): it was captured from the PDF of
  that layout with the script of the task folder (`red-proof/dump_old.exs`, the capture in
  `red-proof/before/`) and is frozen here. Every item below must come out of the FormPrint layout
  (containment, not identity: the engine adds its platform-wide conventions, the numbered column
  headers "1. Party", the page footer and, in kk, the machine-draft notice; the owner confirms
  them). The items are: the title, the number label, the version, the issued and the event time
  with the offset, the note, the from and to side (the commission and the write-off have one side
  column), the stored decimal quantity of every line, the reason texts and the signer rows.
  """

  use ExUnit.Case, async: true

  alias Letflow.Documents.FormPrint
  alias Letflow.Modules.Assets.FormAct
  alias Letflow.Modules.Stock.CountPrintTest.PdfProbe

  @org_a "00000000-0000-0000-0000-0000000000a1"
  @org_b "00000000-0000-0000-0000-0000000000a2"
  @loc_a "00000000-0000-0000-0000-0000000000b1"
  @emp_a "00000000-0000-0000-0000-0000000000c1"
  @emp_b "00000000-0000-0000-0000-0000000000c2"
  @card "00000000-0000-0000-0000-0000000000d1"

  # The title of each act in each language (the golden).
  @titles %{
    {"commission", :ru} => "Акт ввода в эксплуатацию",
    {"commission", :kk} => "Пайдалануға беру актісі",
    {"commission", :en} => "Act of commissioning",
    {"change", :ru} => "Акт смены держателя",
    {"change", :kk} => "Ұстаушыны ауыстыру актісі",
    {"change", :en} => "Act of change of holder",
    {"handover", :ru} => "Акт передачи",
    {"handover", :kk} => "Тапсыру актісі",
    {"handover", :en} => "Act of hand over",
    {"writeoff", :ru} => "Акт списания",
    {"writeoff", :kk} => "Есептен шығару актісі",
    {"writeoff", :en} => "Act of write-off"
  }

  # The head of the act (the number label, the version, the two times and the note), per language.
  @head %{
    ru: ["Номер: AXX-1", "Версия: 1", "Выдан: 04-11-2026 10:00 (UTC+05:00)"],
    kk: ["Нөмірі: AXX-1", "Нұсқа: 1", "Берілген уақыты: 04-11-2026 10:00 (UTC+05:00)"],
    en: ["Number: AXX-1", "Version: 1", "Issued at: 2026-11-04 10:00 (UTC+05:00)"]
  }

  @event_time %{
    ru: "Время операции: 04-11-2026 10:00 (UTC+05:00)",
    kk: "Операция уақыты: 04-11-2026 10:00 (UTC+05:00)",
    en: "Event time: 2026-11-04 10:00 (UTC+05:00)"
  }

  @note %{ru: "Примечание: Note text", kk: "Ескертпе: Note text", en: "Note: Note text"}

  # The rows of the sides: the organisation unit, the place, the material responsible and the
  # actual user. The one-sided acts (the commission and the write-off) print one column, the
  # two-sided acts (the change and the hand over) print from and to.
  @side_values %{
    ru: [
      "Подразделение",
      "UA Alpha",
      "Место",
      "LA ShelfA",
      "Материально ответственное лицо",
      "Anna Alpha E-1",
      "Boris Beta E-2",
      "Фактический пользователь"
    ],
    kk: [
      "Бөлімше",
      "UA Alpha",
      "Орын",
      "LA ShelfA",
      "Материалдық жауапты тұлға",
      "Anna Alpha E-1",
      "Boris Beta E-2",
      "Нақты пайдаланушы"
    ],
    en: [
      "Department",
      "UA Alpha",
      "Location",
      "LA ShelfA",
      "Material responsible",
      "Anna Alpha E-1",
      "Boris Beta E-2",
      "Actual user"
    ]
  }

  # The line of the act: the number, the inventory number, the name and the stored quantity.
  @line %{
    ru: ["INV-1", "Laptop", "1 234,5"],
    kk: ["INV-1", "Laptop", "1 234,5"],
    en: ["INV-1", "Laptop", "1,234.5"]
  }

  # The signer rows: the role, the full name and the personnel code.
  @signer_head %{
    ru: ["Подписи"],
    kk: ["Қолдар"],
    en: ["Signatures"]
  }

  # The signers of each act: the role and the name of the signer.
  @signers %{
    {"commission", :ru} => ["Принял", "Anna Alpha", "E-1", "Ввёл в эксплуатацию"],
    {"commission", :kk} => ["Қабылдаған", "Anna Alpha", "E-1", "Пайдалануға берген"],
    {"commission", :en} => ["Received by", "Anna Alpha", "E-1", "Commissioned by"],
    {"change", :ru} => ["Сдал", "Anna Alpha", "E-1", "Принял", "Boris Beta", "E-2"],
    {"change", :kk} => ["Тапсырған", "Anna Alpha", "E-1", "Қабылдаған", "Boris Beta", "E-2"],
    {"change", :en} => ["Handed over by", "Anna Alpha", "E-1", "Received by", "Boris Beta", "E-2"],
    {"handover", :ru} => ["Сдал", "Anna Alpha", "E-1", "Принял", "Boris Beta", "E-2"],
    {"handover", :kk} => ["Тапсырған", "Anna Alpha", "E-1", "Қабылдаған", "Boris Beta", "E-2"],
    {"handover", :en} => [
      "Handed over by",
      "Anna Alpha",
      "E-1",
      "Received by",
      "Boris Beta",
      "E-2"
    ],
    {"writeoff", :ru} => ["Материально ответственное лицо", "Anna Alpha", "E-1"],
    {"writeoff", :kk} => ["Материалдық жауапты тұлға", "Anna Alpha", "E-1"],
    {"writeoff", :en} => ["Material responsible", "Anna Alpha", "E-1"]
  }

  # The reason of the write-off (the only act that carries one).
  @reason %{ru: "Причина: Сломан", kk: "Себебі: Сынған", en: "Reason: Broken"}
  @reason_text %{ru: "Пояснение: dropped", kk: "Түсініктеме: dropped", en: "Details: dropped"}

  defp header do
    %{
      "org_unit_id" => @org_a,
      "to_org_unit_id" => @org_b,
      "location_id" => @loc_a,
      "from_location_id" => @loc_a,
      "material_responsible_id" => @emp_a,
      "actual_user_id" => @emp_b,
      "from_material_responsible_id" => @emp_a,
      "from_actual_user_id" => @emp_b,
      "to_material_responsible_id" => @emp_b,
      "to_actual_user_id" => @emp_a,
      "event_time" => "2026-11-04T05:00:00Z",
      "note" => "Note text",
      "reason_code" => "broken",
      "reason_text" => "dropped"
    }
  end

  defp issued(kind) do
    %{
      number_label: "AXX-1",
      version_no: 1,
      issued_at: "2026-11-04T05:00:00Z",
      content: %{
        "kind" => kind,
        "header" => header(),
        "lines" => [%{"line_no" => 1, "asset_id" => @card, "quantity" => "1234.500000000"}]
      }
    }
  end

  defp names do
    %{
      offsets: %{issued_at: 18_000, event_time: 18_000},
      org_units: %{
        @org_a => %{code: "UA", name: "Alpha"},
        @org_b => %{code: "UB", name: "Beta"}
      },
      locations: %{@loc_a => %{code: "LA", name: "ShelfA"}},
      employees: %{
        @emp_a => %{full_name: "Anna Alpha", code: "E-1"},
        @emp_b => %{full_name: "Boris Beta", code: "E-2"}
      },
      cards: %{@card => %{inventory_number: "INV-1", name: "Laptop"}}
    }
  end

  defp build(kind, lang) do
    FormPrint.build(
      FormAct.form(kind),
      FormAct.data(issued(kind), names(), kind, lang),
      Atom.to_string(lang),
      :pdf
    )
  end

  describe "G1 the printed text is the text of the code-built layout" do
    for kind <- ~w(commission change handover writeoff), lang <- [:ru, :kk, :en] do
      test "#{kind} #{lang}: title, head, sides, the line, the reason and the signers" do
        kind = unquote(kind)
        lang = unquote(lang)

        assert {:ok, pdf} = build(kind, lang)
        assert "%PDF-" <> _ = pdf
        text = PdfProbe.items(pdf)

        expected =
          [@titles[{kind, lang}]] ++
            @head[lang] ++
            [@event_time[lang], @note[lang]] ++
            @side_values[lang] ++
            @line[lang] ++ @signer_head[lang] ++ @signers[{kind, lang}]

        expected =
          if kind == "writeoff",
            do: expected ++ [@reason[lang], @reason_text[lang]],
            else: expected

        for item <- expected do
          assert item in text, "#{kind} #{lang}: #{inspect(item)} is not in the print"
        end
      end
    end
  end

  test "G1b the note prints when the document has one, and stays out when it has none" do
    assert {:ok, pdf} = build("commission", :en)
    assert "Note: Note text" in PdfProbe.items(pdf)

    without = %{
      issued("commission")
      | content: put_in(issued("commission").content["header"]["note"], nil)
    }

    {:ok, pdf} =
      FormPrint.build(
        "asset_act_commission",
        FormAct.data(without, names(), "commission", :en),
        "en",
        :pdf
      )

    refute Enum.any?(PdfProbe.items(pdf), &String.starts_with?(&1, "Note"))
  end

  test "G2 the four acts are shipped forms of the engine and the catalog holds every wording" do
    for kind <- FormAct.kinds() do
      form = FormAct.form(kind)
      assert form in FormPrint.forms()
      assert {:ok, layout} = FormPrint.layout(form)
      assert FormPrint.validate_layout(layout, FormPrint.catalog()) == :ok, form
      assert FormPrint.languages(layout, FormPrint.catalog(), %{}) == ["ru", "kk", "en"], form
    end
  end

  test "G3 every label of the four layouts has a ru, a kk and an en text" do
    catalog = FormPrint.catalog()

    for kind <- FormAct.kinds() do
      {:ok, layout} = FormPrint.layout(FormAct.form(kind))

      for block <- layout["blocks"], key <- labels_of(block) do
        for lang <- ~w(ru kk en) do
          text = FormPrint.catalog_text(catalog, key, lang)
          assert text != "", "#{key} #{lang}"
        end
      end
    end
  end

  test "G4 the act kinds are the four acts and their ids" do
    assert FormAct.kinds() == ~w(commission change handover writeoff)
    assert FormAct.form("commission") == "asset_act_commission"
    assert FormAct.form("writeoff") == "asset_act_writeoff"
  end

  describe "G6 the projection of the act" do
    test "the two-sided acts print the from and the to side of the kind, the one-sided acts one column" do
      handover = FormAct.data(issued("handover"), names(), "handover", :en)
      [org, place, responsible, user] = handover["sides"]
      assert org["what"] == "Department"
      assert org["from"] == "UA Alpha" and org["to"] == "UB Beta"
      # the fixture's header of the hand over carries no to_location_id: the place of the to side
      # is empty, as it was before the change
      assert place["from"] == "LA ShelfA" and place["to"] == ""
      assert responsible["from"] == "Anna Alpha E-1" and responsible["to"] == "Boris Beta E-2"
      assert user["from"] == "Boris Beta E-2" and user["to"] == "Anna Alpha E-1"

      commission = FormAct.data(issued("commission"), names(), "commission", :en)
      [org, _place, _responsible, _user] = commission["sides"]
      assert org["side"] == "UA Alpha"
      refute Map.has_key?(org, "from")

      writeoff = FormAct.data(issued("writeoff"), names(), "writeoff", :en)
      [org, _place, _responsible, _user] = writeoff["sides"]
      assert org["side"] == "UA Alpha"
    end

    test "the signers of the act: the roles, the names and the empty signature lines" do
      commission = FormAct.data(issued("commission"), names(), "commission", :en)
      assert [one, two] = commission["signers"]
      assert one["role"] == "Received by" and one["full_name"] == "Anna Alpha"
      assert one["code"] == "E-1" and one["signature"] == "" and one["date"] == ""
      assert two["role"] == "Commissioned by" and two["full_name"] == ""

      writeoff = FormAct.data(issued("writeoff"), names(), "writeoff", :en)
      assert [one] = writeoff["signers"]
      assert one["role"] == "Material responsible" and one["full_name"] == "Anna Alpha"

      change = FormAct.data(issued("change"), names(), "change", :en)
      assert [one, two] = change["signers"]
      assert one["role"] == "Handed over by" and one["full_name"] == "Anna Alpha"
      assert two["role"] == "Received by" and two["full_name"] == "Boris Beta"
    end

    test "the write-off carries its reason, the other acts carry none" do
      writeoff = FormAct.data(issued("writeoff"), names(), "writeoff", :en)
      assert writeoff["reason"] == "Broken" and writeoff["hide_reason"] == false
      assert writeoff["reason_text"] == "dropped" and writeoff["hide_reason_text"] == false

      unknown = %{
        issued("writeoff")
        | content: put_in(issued("writeoff").content["header"]["reason_code"], "nonsense")
      }

      data = FormAct.data(unknown, names(), "writeoff", :en)
      assert data["reason"] == "" and data["hide_reason"] == true

      commission = FormAct.data(issued("commission"), names(), "commission", :en)
      refute Map.has_key?(commission, "reason")
    end

    test "a name that cannot be resolved prints as empty text, never as the raw id" do
      gone = "cccccccc-0000-0000-0000-000000000003"
      header = Map.put(header(), "org_unit_id", gone)

      doc = %{
        issued("commission")
        | content: %{issued("commission").content | "header" => header}
      }

      data = FormAct.data(doc, names(), "commission", :en)
      assert [org, _place, _responsible, _user] = data["sides"]
      assert org["side"] == ""
      refute inspect(data, limit: :infinity) =~ gone
    end

    test "a malformed header and lines never raise (INV-8)" do
      doc = %{content: %{"kind" => "commission", "header" => nil, "lines" => "bad"}}

      for lang <- [:ru, :kk, :en] do
        data = FormAct.data(doc, %{}, "commission", lang)
        assert data["lines"] == []

        assert {:ok, "%PDF-" <> _} =
                 FormPrint.build("asset_act_commission", data, Atom.to_string(lang), :pdf)
      end
    end

    test "the mapper is pure: no database, no clock, no process" do
      src = File.read!("lib/letflow/modules/assets/form_act.ex")
      refute src =~ "Repo"
      refute src =~ "attach_artefact"
    end
  end

  defp labels_of(%{"type" => "table"} = b), do: Enum.map(b["columns"], & &1["label"])
  defp labels_of(%{"type" => "boxed_pairs", "cells" => cells}), do: Enum.map(cells, & &1["label"])
  defp labels_of(%{"label" => label}), do: [label]
  defp labels_of(_), do: []
end

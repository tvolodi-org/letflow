Code.require_file("../modules/stock/count_print_probe.exs", __DIR__)

defmodule Letflow.Documents.FormPrintLanguageTest do
  @moduledoc """
  T-4732: the print engine takes the language of the FORM.

  The language set of a form is the set of languages its own catalog texts exist in: the state
  forms (З-1..З-7, Инв-8/10/18, ДА-1..4) carry the legal wording, which exists in Russian and
  Kazakh only, and keep exactly that; a working form carries the application's own neutral labels
  and may carry `en` as well. A missing translation fails closed: the form is refused with the
  reason the engine already used for an unsupported language, and no bytes are printed.

  Pure (no database): the layout, the catalog and the two renderers. IDs L1..L6.
  """

  use ExUnit.Case, async: true

  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.FormTemplate
  alias Letflow.FormTemplateDocx, as: D
  alias Letflow.Modules.Stock.CountPrintTest.PdfProbe

  @state_forms ~w(z1 z2 z3 z5 z6 z7 inv8 inv10 inv18 da1 da2 da3 da4)

  # A working form: the application's own neutral labels, its own arrangement.
  defp layout do
    %{
      "form_layout_version" => 1,
      "form" => "working",
      "blocks" => [
        %{"type" => "title", "label" => "w.title"},
        %{"type" => "field", "label" => "w.number", "key" => "number"},
        %{
          "type" => "signature",
          "label" => "w.sig",
          "key" => "sig",
          "parts" => ["position", "name"]
        }
      ]
    }
  end

  # The catalog of that form: the platform's own words in the three languages of the product.
  defp catalog(overrides \\ %{}) do
    Map.merge(
      %{
        "w.title" => cat("Накладная", "Қағаз", "Goods issue note"),
        "w.number" => cat("Номер", "Нөмір", "Number"),
        "w.sig" => cat("Получил", "Алды", "Received"),
        "cap.position" => cat("Должность", "Лауазымы", "Position"),
        "cap.name" => cat("ФИО", "Аты-жөні", "Name"),
        "page.word" => cat("Страница", "Бет", "Page"),
        "page.of" => cat("из", "/", "of")
      },
      overrides
    )
  end

  defp cat(ru, kk, en),
    do: %{"ru" => ru, "kk" => kk, "en" => en, "kk_status" => "official"}

  defp data do
    %{
      "number" => "DOC-7",
      "sig" => "Иванов И.",
      "sig_position" => "Кладовщик"
    }
  end

  defp docx_text(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {n, _} -> n == ~c"word/document.xml" end)
    xml |> String.replace("</w:p>", "\n") |> String.replace(~r/<[^>]+>/, "")
  end

  describe "the language of the form" do
    test "L1 a working form prints in the third language its catalog holds" do
      cat = catalog()

      assert "en" in FormPrint.languages(layout(), cat, %{})

      assert {:ok, pdf} =
               FormPrint.build("working", data(), "en", :pdf, layout: layout(), catalog: cat)

      items = PdfProbe.items(pdf)
      assert "Goods issue note" in items
      assert Enum.any?(items, &(&1 =~ "Number"))
      assert Enum.any?(items, &(&1 =~ "DOC-7"))
      # the footer words of the platform follow the language too
      assert Enum.any?(items, &(&1 =~ "Page 1 of 1"))
      refute Enum.any?(items, &(&1 =~ "Накладная"))

      assert {:ok, docx} =
               FormPrint.build("working", data(), "en", :docx, layout: layout(), catalog: cat)

      assert docx_text(docx) =~ "Goods issue note"
    end

    test "L2 a missing translation is refused, and the lookup does not raise" do
      # one label of the form has no `en` text: the form does not speak English
      cat =
        catalog(%{"w.number" => %{"ru" => "Номер", "kk" => "Нөмір", "kk_status" => "official"}})

      refute "en" in FormPrint.languages(layout(), cat, %{})

      assert {:error, :lang_not_supported} =
               FormPrint.build("working", data(), "en", :pdf, layout: layout(), catalog: cat)

      assert {:error, :lang_not_supported} =
               FormPrint.build("working", data(), "en", :docx, layout: layout(), catalog: cat)

      # the catalog lookup answers an empty text, it does not raise
      assert FormPrint.catalog_text(cat, "w.number", "en") == ""
      assert FormPrint.catalog_text(cat, "w.number", "ru") == "Номер"

      # the form still prints in the languages it has
      assert {:ok, _pdf} =
               FormPrint.build("working", data(), "ru", :pdf, layout: layout(), catalog: cat)
    end
  end

  describe "the state forms keep their two languages" do
    test "L3 every state form supports exactly ru and kk, and refuses en as before" do
      for form <- @state_forms do
        {:ok, form_layout} = FormPrint.layout(form)

        assert FormPrint.languages(form_layout, FormPrint.catalog(), %{}) == ["ru", "kk"],
               "the language set of #{form} moved"

        assert {:error, :lang_not_supported} = FormPrint.build(form, %{}, "en", :pdf)
        assert {:error, :lang_not_supported} = FormPrint.build(form, %{}, "en", :docx)
      end
    end

    test "L4 the shipped catalog keeps its ru, kk and kk_status on every key" do
      cat = FormPrint.catalog()

      assert map_size(cat) >= 693

      for {key, entry} <- cat do
        assert is_binary(entry["ru"]) and entry["ru"] != "", key
        assert is_binary(entry["kk"]) and entry["kk"] != "", key
        assert is_binary(entry["kk_status"]), key
      end
    end
  end

  describe "the company template serves every language of its form" do
    test "L5 the platform's own words come from the catalog per language, the company's as typed" do
      # the shipped catalog with an English text beside every text it holds
      cat =
        Map.new(FormPrint.catalog(), fn {key, entry} ->
          {key, Map.put(entry, "en", "EN-" <> key)}
        end)

      assert "en" in FormPrint.languages(elem(FormPrint.layout("z2"), 1), cat, %{})

      bytes = D.valid("z2") |> D.zip()

      assert {:ok, docx} = FormTemplate.fill("z2", bytes, data(), "en", catalog: cat)

      text = docx_text(docx)
      # the legal words of the platform in the language of the print
      assert text =~ "EN-z2.form_code"
      assert text =~ "EN-z2.title"
      refute text =~ "Форма З-2"
      # the company's own values print as typed, in every language
      assert text =~ "DOC-7"
    end

    test "L6 a company template of a state form is still refused in a language the form lacks" do
      bytes = D.valid("z2") |> D.zip()

      assert {:error, :lang_not_supported} = FormTemplate.fill("z2", bytes, data(), "en")
    end
  end

  describe "the machine-draft notice" do
    test "L7 the notice follows the status of the texts of the print language" do
      cat =
        catalog(%{
          "w.title" => %{
            "ru" => "Накладная",
            "kk" => "Қағаз",
            "en" => "Goods issue note",
            "kk_status" => "machine_draft",
            "en_status" => "machine_draft"
          },
          "draft_notice" => %{
            "ru" => "Машинный перевод",
            "kk" => "Машиналық аударма",
            "en" => "Machine translation",
            "kk_status" => "official"
          }
        })

      model = FormPrint.resolve(layout(), data(), "kk", cat)
      assert {:notice, "Машиналық аударма"} = List.last(model)

      model = FormPrint.resolve(layout(), data(), "en", cat)
      assert {:notice, "Machine translation"} = List.last(model)

      # the Russian wording carries no status, so it prints no notice (as before)
      model = FormPrint.resolve(layout(), data(), "ru", cat)
      refute Enum.any?(model, &match?({:notice, _}, &1))
    end
  end
end

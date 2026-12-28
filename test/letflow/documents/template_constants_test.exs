defmodule Letflow.Documents.TemplateConstantsTest do
  @moduledoc """
  T-5365 (design T-5359 part b): the company's template constants, context level: storage, name
  rules, audit of names only, the tenant boundary, and the print of a company template.
  """

  use Letflow.DataCase, async: false

  import Letflow.DocumentSqlFixture

  alias Letflow.Documents.OfficialFormTemplates, as: OFT
  alias Letflow.Documents.TemplateConstants, as: TC
  alias Letflow.FormTemplateDocx, as: D

  @alice "0d5f6f55-5a3c-4b2e-9a27-6a7d7a4a1c11"
  @secret "SECRET-VALUE-5365"

  setup do
    %{schema_name: schema} = provisioned_tenant!("t5365-const")
    %{schema: schema}
  end

  defp create!(ctx, attrs) do
    {:ok, row} = TC.create(ctx.schema, attrs, @alice)
    row
  end

  defp audit(ctx) do
    %{rows: rows} =
      exec!(
        "SELECT action, before_state::text, after_state::text FROM #{table(ctx.schema, "audit_entries")} WHERE resource_type = 'official_form_constant' ORDER BY timestamp, id"
      )

    rows
  end

  test "create, list, update and delete; a cleared cell is stored as not set", ctx do
    row = create!(ctx, %{"name" => "work_schedule", "value" => "  9-18 ", "value_kk" => ""})
    assert {row.value, row.value_kk, row.value_ru} == {"9-18", nil, nil}
    create!(ctx, %{"name" => "a_first", "value_ru" => "x"})
    assert Enum.map(TC.list(ctx.schema), & &1.name) == ["a_first", "work_schedule"]

    assert {:ok, updated} =
             TC.update(ctx.schema, row.id, %{"name" => "schedule", "value_ru" => "ru"}, @alice)

    assert {updated.name, updated.value, updated.value_ru} == {"schedule", nil, "ru"}
    assert :ok = TC.delete(ctx.schema, row.id, @alice)
    assert {:error, :not_found} = TC.delete(ctx.schema, row.id, @alice)
    assert {:error, :not_found} = TC.update(ctx.schema, "nope", %{"name" => "x"}, @alice)
  end

  test "name rules and value bounds are refused with a field and a code", ctx do
    for name <- ["", "Work", "a.kk", "a b", "сөз", String.duplicate("a", 61), nil, 7] do
      assert {:error, {:invalid, "name", :invalid_name}} =
               TC.create(ctx.schema, %{"name" => name}, @alice),
             inspect(name)
    end

    assert {:ok, _} = TC.create(ctx.schema, %{"name" => String.duplicate("a", 60)}, @alice)
    create!(ctx, %{"name" => "taken"})

    assert {:error, {:invalid, "name", :name_taken}} =
             TC.create(ctx.schema, %{"name" => "taken"}, @alice)

    long = String.duplicate("я", 501)

    assert {:error, {:invalid, "value_kk", :too_long}} =
             TC.create(ctx.schema, %{"name" => "v", "value_kk" => long}, @alice)

    assert {:error, {:invalid, "value", :too_long}} =
             TC.create(
               ctx.schema,
               %{"name" => "v", "value" => String.duplicate("a", 9_000)},
               @alice
             )

    assert {:error, {:invalid, "value_ru", :invalid_value}} =
             TC.create(ctx.schema, %{"name" => "v", "value_ru" => <<255>>}, @alice)

    assert {:error, {:invalid, "value", :invalid_value}} =
             TC.create(ctx.schema, %{"name" => "v", "value" => %{}}, @alice)

    refute Enum.any?(TC.list(ctx.schema), &(&1.name == "v"))
  end

  test "a company holds at most #{TC.max_constants()} constants", ctx do
    for n <- 1..TC.max_constants(), do: create!(ctx, %{"name" => "c#{n}"})

    assert {:error, {:invalid, "name", :too_many}} =
             TC.create(ctx.schema, %{"name" => "one_more"}, @alice)
  end

  test "the audit holds the name only, never a value", ctx do
    row = create!(ctx, %{"name" => "preamble", "value" => @secret})
    {:ok, _} = TC.update(ctx.schema, row.id, %{"name" => "preamble2", "value" => @secret}, @alice)
    :ok = TC.delete(ctx.schema, row.id, @alice)

    assert [
             ["document.official_form_constant_created", nil, created],
             ["document.official_form_constant_updated", before, _],
             ["document.official_form_constant_deleted", _, nil]
           ] = audit(ctx)

    assert Jason.decode!(created) == %{"name" => "preamble"}
    assert Jason.decode!(before) == %{"name" => "preamble"}
    refute inspect(audit(ctx)) =~ @secret
  end

  test "a constant of one company is not seen by another", ctx do
    row = create!(ctx, %{"name" => "mine", "value" => "v"})
    %{schema_name: other} = provisioned_tenant!("t5365-other")

    assert TC.list(other) == []
    assert TC.for_print(other) == %{}
    assert {:error, :not_found} = TC.update(other, row.id, %{"name" => "stolen"}, @alice)
    assert {:error, :not_found} = TC.delete(other, row.id, @alice)
  end

  test "a print of the company's own copy takes the constants of the company", ctx do
    create!(ctx, %{"name" => "work_schedule", "value" => "SCHEDULE-MARK"})
    bytes = D.valid("z2") |> D.body(D.p("work_schedule")) |> D.zip()
    {:ok, row} = OFT.upload(ctx.schema, %{form: "z2", locale: "ru", bytes: bytes}, @alice)
    # A constant is a known name: no "prints blank" warning for it.
    refute Enum.any?(row.summary.warnings, &(&1.name == "work_schedule"))
    {:ok, _} = OFT.activate(ctx.schema, row.id, %{reason_code: "go_live"}, @alice)

    assert {:ok, printed} = OFT.print_docx(ctx.schema, "z2", %{}, "ru")
    assert D.unpack(printed)["word/document.xml"] =~ "SCHEDULE-MARK"
  end

  test "the system names hold the names of every form, so a clash is found", _ctx do
    system = TC.system_names()
    assert MapSet.member?(system, "org_name")
    assert MapSet.member?(system, "company_legal_address")
    refute MapSet.member?(system, "work_schedule")
  end
end

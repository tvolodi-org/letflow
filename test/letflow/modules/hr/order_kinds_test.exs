defmodule Letflow.Modules.Hr.OrderKindsTest do
  @moduledoc """
  T-4424 (HR slice H2, B1) and T-4428 (HR slice H2, B5): the kind registry, the three
  series and the KZ default print forms of the kinds.

  The kk wording of the two forms is our own text, not the Ministry's (A-25: the officer approves
  our wording later), so it carries the status `machine_draft` and the kk output carries the draft
  notice of the catalog.
  """
  use ExUnit.Case, async: true

  alias Letflow.CountryPack
  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.FormTemplate.Fields
  alias Letflow.Modules.Hr.OrderKinds
  alias Letflow.Modules.Hr.OrderPrint

  # The print form of every kind of the order engine (T-4428, T-4437: the hiring kind names
  # `hr_order_hire`; T-4459: the leave kind names `hr_order_leave`; T-4591 adds the three time
  # kinds).
  @forms [
    "hr_order_bonus",
    "hr_order_business_trip",
    "hr_order_cancel",
    "hr_order_dismissal_agreement",
    "hr_order_dismissal_probation",
    "hr_order_hire",
    "hr_order_leave",
    "hr_order_overtime",
    "hr_order_transfer",
    "hr_order_weekend_work"
  ]

  defp labels({:ok, layout}) do
    for b <- layout["blocks"],
        k <-
          [b["label"], b["stamp"]] ++
            Enum.flat_map(b["columns"] || [], &[&1["label"], &1["group"]]) ++
            Enum.flat_map(b["cells"] || [], &[&1["label"]]) ++
            [get_in(b, ["totals", "label"])],
        k != nil,
        do: k
  end

  defp docx_xml(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {n, _} -> n == ~c"word/document.xml" end)
    xml
  end

  test "K-1: the registry holds bonus, cancellation, hiring (H3 B2), dismissal (H4-1), leave (H5-2), the time kinds (T-4591) and the transfer (T-4775)" do
    assert OrderKinds.kinds() ==
             [
               "bonus",
               "business_trip",
               "cancellation",
               "dismissal",
               "hiring",
               "leave",
               "overtime",
               "transfer",
               "weekend_work"
             ]

    assert OrderKinds.known?("bonus")
    assert OrderKinds.series("hiring") == {:ok, "ls"}
    assert {:ok, %{employees: {1, 1}}} = OrderKinds.fetch("hiring")
    refute OrderKinds.known?(nil)
  end

  # T-4750: the start of every kind -- the "New order" menu of the register is built from the
  # registry, so the kinds the module knows and the kinds the menu offers cannot drift apart.
  describe "T-4750 the start of every kind" do
    test "every registered kind has a start or a documented reason" do
      assert OrderKinds.starts_cover_kinds?()
    end

    test "the start of every kind says where the web opens it" do
      starts = OrderKinds.starts()

      assert starts["bonus"].start == :draft
      assert starts["weekend_work"].start == :draft
      assert starts["overtime"].start == :draft
      assert starts["business_trip"].start == :draft
      assert starts["hiring"].start == :hiring
      assert starts["leave"].start == :employee_tab
      assert starts["leave"].tab == "leave"
      assert starts["dismissal"].start == :employee_tab
      assert starts["dismissal"].tab == "dismissal"
      assert starts["cancellation"].start == :cancel_order
      # T-4835 (the gap analysis P-10, BP-HR-81): the transfer order is written by hand, so it
      # opens as a draft in the register.
      assert starts["transfer"].start == :draft
    end

    test "the kinds the caller may create carry the start, the permission and the types" do
      items = OrderKinds.creatable_kinds(fn _permission -> true end)

      assert length(items) == length(OrderKinds.kinds())

      for item <- items do
        assert item["available"] == true
        assert item["permission"] == "HrAccess"
        assert is_binary(item["start"])
      end

      # the transfer order has its start in the web: a draft of the register
      transfer = Enum.find(items, &(&1["kind"] == "transfer"))
      assert transfer["start"] == "draft"

      bonus = Enum.find(items, &(&1["kind"] == "bonus"))
      assert bonus["start"] == "draft"
      assert bonus["types"] == []

      dismissal = Enum.find(items, &(&1["kind"] == "dismissal"))
      assert dismissal["start"] == "employee_tab"
      assert dismissal["tab"] == "dismissal"
      # the dismissal has one form per type: the menu offers one entry per type
      assert dismissal["types"] == ["agreement", "probation_failed"]

      leave = Enum.find(items, &(&1["kind"] == "leave"))
      assert leave["tab"] == "leave"
    end

    test "a kind the caller may not create is not in the list" do
      assert OrderKinds.creatable_kinds(fn _permission -> false end) == []
    end
  end

  test "K-2: bonus is numbered in series K and names 1 to 200 employees" do
    assert OrderKinds.series("bonus") == {:ok, "k"}
    assert {:ok, %{employees: {1, 200}}} = OrderKinds.fetch("bonus")
  end

  test "K-3: cancellation takes the series of the cancelled order, and refuses without one" do
    for s <- OrderKinds.series() do
      assert OrderKinds.series("cancellation", s) == {:ok, s}
    end

    assert OrderKinds.series("cancellation") == {:error, :series_required}
    assert OrderKinds.series("cancellation", "zz") == {:error, :series_required}
    assert OrderKinds.series("nope") == {:error, :unknown_kind}
  end

  test "K-4: each series has a register type and a definition key" do
    assert OrderKinds.series() == ["ls", "k", "p"]
    assert OrderKinds.register_type("ls") == {:ok, "hr_order_reg_ls"}
    assert OrderKinds.register_type("x") == :error
    assert OrderKinds.definition_key("p") == "hr.order.p"
  end

  test "P-1: every layout validates against the catalog and every label has ru and kk" do
    cat = FormPrint.catalog()

    for form <- @forms do
      assert form in FormPrint.forms()
      {:ok, layout} = FormPrint.layout(form)
      assert FormPrint.validate_layout(layout, cat) == :ok, form

      for key <- labels({:ok, layout}) do
        assert %{"ru" => ru, "kk" => kk} = cat[key], key
        assert ru != "" and kk != ""
      end
    end
  end

  test "P-2: the kk wording of our own templates is a machine draft" do
    cat = FormPrint.catalog()

    for form <- @forms do
      {:ok, layout} = FormPrint.layout(form)

      for key <- labels({:ok, layout}) do
        assert cat[key]["kk_status"] == "machine_draft", "#{form} #{key}"
      end
    end
  end

  test "P-3: the kk output carries the draft notice, the ru output does not" do
    notice = FormPrint.catalog()["draft_notice"]

    for form <- @forms do
      {:ok, kk} = FormPrint.build(form, %{}, "kk", :docx)
      assert docx_xml(kk) =~ notice["kk"], form
      {:ok, ru} = FormPrint.build(form, %{}, "ru", :docx)
      refute docx_xml(ru) =~ notice["kk"], form
    end
  end

  test "P-4: every form is a KZ default, so a tenant may copy it" do
    for form <- @forms do
      assert form in CountryPack.print_forms("KZ")
    end
  end

  test "P-5: the kind registry names the print form of every kind" do
    assert OrderKinds.print_form("bonus") == {:ok, "hr_order_bonus"}
    assert OrderKinds.print_form("cancellation") == {:ok, "hr_order_cancel"}
    assert OrderKinds.print_form("hiring") == {:ok, "hr_order_hire"}
    # T-4459 (H5-4): the leave order has its print template now.
    assert OrderKinds.print_form("leave") == {:ok, "hr_order_leave"}
    assert OrderPrint.empty_data("leave") == {:ok, "hr_order_leave", %{}}
    assert OrderKinds.print_form(nil) == {:error, :unknown_order_kind}
  end

  test "P-8: the three time kinds name their print form and are numbered in К and П (T-4591)" do
    for {kind, series, max} <- [
          {"weekend_work", "k", 200},
          {"overtime", "k", 1},
          {"business_trip", "p", 1}
        ] do
      assert OrderKinds.series(kind) == {:ok, series}
      assert {:ok, %{employees: {1, ^max}}} = OrderKinds.fetch(kind)
      assert OrderKinds.print_form(kind) == {:ok, "hr_order_" <> kind}
      assert OrderPrint.empty_data(kind) == {:ok, "hr_order_" <> kind, %{}}
      # T-4697: the effect needs a real order; an empty one is refused, nothing is written
      assert OrderKinds.post(kind, %{}, %{}) == {:error, {:field_invalid, "body"}}
      assert OrderKinds.reverse(kind, %{}, %{}) == {:error, :order_not_cancellable}
    end
  end

  test "P-6: the empty form carries no value at all" do
    assert OrderPrint.empty_data("bonus") == {:ok, "hr_order_bonus", %{}}
    assert OrderPrint.empty_data("cancellation") == {:ok, "hr_order_cancel", %{}}
    assert OrderPrint.empty_data("nope") == {:error, :unknown_order_kind}

    for form <- @forms do
      {:ok, bin} = FormPrint.build(form, %{}, "ru", :pdf)
      assert byte_size(bin) > 0
    end
  end

  test "P-9: the transfer kind is numbered in К, names one card and its print form (T-4775)" do
    assert OrderKinds.series("transfer") == {:ok, "k"}
    assert {:ok, %{employees: {1, 1}}} = OrderKinds.fetch("transfer")
    assert OrderKinds.print_form("transfer") == {:ok, "hr_order_transfer"}
    assert OrderPrint.empty_data("transfer") == {:ok, "hr_order_transfer", %{}}
    assert "transfer" in OrderKinds.printable_kinds()
  end

  test "P-7: the order fields and the signer are in the field picker of the form" do
    {:ok, %{groups: groups}} = Fields.catalog("hr_order_bonus")
    names = for g <- groups, e <- g.entries, do: e.name

    for name <- [
          "number",
          "order_date",
          "basis",
          "reason",
          "lines.employee",
          "lines.amount",
          "sig.signer.name",
          "sig.signer.position"
        ] do
      assert name in names, name
    end

    {:ok, %{groups: groups}} = Fields.catalog("hr_order_cancel")
    names = for g <- groups, e <- g.entries, do: e.name
    assert "cancels_number" in names
    assert "cancels_date" in names
    assert "employees" in names
  end
end

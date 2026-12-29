defmodule Letflow.ProductionTenantOnboardingRunbookTest do
  @moduledoc """
  T-2220: `docs/runbooks/production-tenant-onboarding.md` keeps its module order, checked names, repo paths
  and step structure in step with the code. No database. R1 and R5 are shown to bite on an in-memory copy.

  T-2388: the reason texts in the runbook's four-eyes calls are ones the product's own reason rule
  accepts, and the runbook names every four-eyes step of the shipped stock pack.
  """

  use ExUnit.Case, async: true

  alias Letflow.Audit.Reason
  alias Letflow.Modules.Catalog
  alias Letflow.Release.TenantOnboardingCheck

  @root Path.expand("../..", __DIR__)
  @runbook Path.join(@root, "docs/runbooks/production-tenant-onboarding.md")

  defp text, do: File.read!(@runbook)

  defp module_line(src) do
    [line] = Regex.run(~r/^Default modules, in install order:.*$/m, src)
    Regex.scan(~r/`([a-z_]+)`/, line) |> Enum.map(&List.last/1)
  end

  defp order_valid?(ids) do
    ids
    |> Enum.with_index()
    |> Enum.all?(fn {id, i} ->
      {:ok, entry} = Catalog.fetch(id)
      Enum.all?(entry.manifest().depends_on, &(&1 in Enum.take(ids, i)))
    end)
  end

  defp steps(src) do
    parts = Regex.split(~r/^### Step /m, src)
    tl(parts) |> Enum.map(&("### Step " <> &1))
  end

  defp steps_ok?(src) do
    sections = steps(src)

    numbers = Enum.map(sections, fn s -> Regex.run(~r/^### Step (\d+)\./, s) |> List.last() end)

    sections != [] and
      numbers == Enum.map(0..(length(sections) - 1), &Integer.to_string/1) and
      Enum.all?(sections, fn s ->
        Enum.all?(
          ["**Who:**", "**Do:**", "**Check:**", "**Rollback:**"],
          &String.contains?(s, &1)
        )
      end)
  end

  test "R1: the module line equals the check's default list and is a valid dependency order" do
    ids = module_line(text())
    assert ids == TenantOnboardingCheck.default_modules()
    assert order_valid?(ids)

    refute order_valid?(["stock", "org", "locations", "catalog_items", "codes"])
  end

  test "R2: the runbook names the checked document types, tables and the release call" do
    src = text()

    for name <- TenantOnboardingCheck.document_types() ++ TenantOnboardingCheck.tables(),
        do: assert(src =~ name)

    assert src =~ "Letflow.Release.tenant_onboarding_check"
    Code.ensure_loaded!(Letflow.Release)
    assert function_exported?(Letflow.Release, :tenant_onboarding_check, 2)
  end

  test "R3: every repo path the runbook cites exists" do
    paths =
      Regex.scan(~r/`((?:docs|priv|lib|scripts|test)\/[^`\s]+)`/, text())
      |> Enum.map(&List.last/1)
      |> Enum.map(&String.trim_trailing(&1, ":"))
      |> Enum.reject(&(String.contains?(&1, "<") or String.contains?(&1, "*")))

    assert paths != []
    for p <- paths, do: assert(File.exists?(Path.join(@root, p)), "missing: #{p}")
  end

  test "R4: no secret-shaped text" do
    src = text()
    refute src =~ ~r/lf_tok_[A-Za-z0-9]/
    refute src =~ ~r/password\s*[:=]\s*\S/i
    refute src =~ ~r/[A-Za-z0-9._%+-]+@(?!<)[A-Za-z0-9-]+\.[a-z]{2,}/
  end

  test "R5: the steps are numbered without a gap and each has Who/Do/Check/Rollback" do
    src = text()
    assert steps_ok?(src)

    # bite: a copy with one Check line removed, and one with a number out of order, fail
    refute steps_ok?(String.replace(src, "**Check:**", "", global: false))
    refute steps_ok?(String.replace(src, "### Step 1.", "### Step 999."))
  end

  test "R6 (D-164): the product's reason rule refuses an empty reason" do
    assert Reason.validate("") == :error
    assert Reason.validate(nil) == :error
  end

  test "R6b (D-164): the four-eyes switch route is for a person signed in in the browser" do
    Code.ensure_loaded!(Letflow.Routers.ApprovalRules)

    {:docs_v1, _, :elixir, _, %{"en" => moduledoc}, _, _} =
      Code.fetch_docs(Letflow.Routers.ApprovalRules)

    assert moduledoc =~ ":oidc"
  end

  test "R7 (D-164): the product accepts the reason of every four-eyes call in the runbook" do
    calls = Regex.scan(~r/\{"four_eyes": (?:true|false), "reason": "([^"]+)"\}/, text())
    assert calls != []

    for [_call, reason] <- calls, do: assert(Reason.validate(reason) == {:ok, reason})
  end

  test "R9 (D-164): the rules the runbook names are the shipped stock pack's own four-eyes steps" do
    pack = Jason.decode!(File.read!(Path.join(@root, "priv/modules/stock/pack.json")))

    rules =
      for definition <- pack["definitions"],
          node <- definition["graph"]["nodes"],
          get_in(node, ["attributes", "distinct_from"]) not in [nil, []],
          do: "#{definition["process_key"]} / #{node["id"]}"

    assert Enum.sort(rules) == [
             "stock_opening / approve",
             "stock_quick_count / approve",
             "stock_receive_inspect / approve"
           ]

    src = text()
    for rule <- rules, do: assert(src =~ rule, "the runbook does not name #{rule}")
  end
end

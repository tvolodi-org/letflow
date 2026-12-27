defmodule Letflow.Modules.MesCore.RegistrationTest do
  @moduledoc """
  T-1841 (MES M1) R-01..R-06: the empty `mes_core` shell is a valid, registered manifest with the
  four dependencies. R-07, R-08 (REQ-928): the batch ledger and MesBatchPost. Pure: no database.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Modules.Catalog
  alias Letflow.Modules.MesCore

  @deps ["catalog_items", "locations", "org", "stock"]

  test "R-01: Catalog.validate/1 accepts the mes_core manifest" do
    assert Catalog.validate(MesCore.manifest()) == :ok
  end

  test "R-02: id, version, the four dependencies, and nothing else declared" do
    m = MesCore.manifest()
    assert m.id == "mes_core"
    assert m.version == "0.19.0"
    assert Enum.sort(m.depends_on) == @deps

    assert Enum.sort(m.permissions) == [
             :MesBatchPost,
             :MesBatchReportRead,
             :MesCertificateRead,
             :MesDeviationManage,
             :MesDeviationRead,
             :MesQcManage,
             :MesQcRead,
             :MesRecipeManage,
             :MesRecipeRead,
             :MesTraceRead,
             :MesWorkOrderManage,
             :MesWorkOrderRead
           ]

    assert Enum.sort(Map.keys(m.role_grants)) ==
             [:MES_OPERATOR, :MES_QA_RELEASER, :MES_QC_ANALYST, :MES_SHIFT_LEAD]

    assert length(m.route_policies) == 30

    assert m.manages_entity_types ==
             [
               "mes_recipe",
               "mes_recipe_version",
               "mes_recipe_line",
               "mes_work_order",
               "mes_batch_record",
               "mes_deviation",
               "mes_signature",
               "mes_qc_sample",
               "mes_qc_result"
             ]

    assert m.pack == "modules/mes_core/pack.json"
    assert function_exported?(MesCore, :on_install, 3)
    refute function_exported?(MesCore, :on_install, 2)
    assert function_exported?(MesCore, :router, 0)
  end

  test "R-07 (REQ-928 AC1): the batch event ledger registration and its one posting handler" do
    m = MesCore.manifest()
    assert Map.keys(m.ledger) == ["mes_batch"]
    refute Map.has_key?(m.ledger, "stock")
    reg = m.ledger["mes_batch"]
    assert reg.ledger_ids == {:fixed, ["mes_core:batch"]}
    assert Enum.sort(Map.keys(reg.causes)) == ["consumed", "produced"]
    assert reg.permissions.post == :MesBatchPost
    refute reg.policy == Letflow.Modules.Stock.manifest().ledger["stock"].policy

    assert [%{name: "post_batch_event", posts_ledger: "mes_batch"}] = m.write_handlers
    assert Catalog.validate(m) == :ok
    assert {:ok, _} = Catalog.fetch_ledger("mes_core", "mes_batch")
  end

  test "R-08 (REQ-928 AC3): MesBatchPost is declared with route policies and granted to the operator only" do
    m = MesCore.manifest()
    assert :MesBatchPost in m.permissions
    assert for({role, ps} <- m.role_grants, :MesBatchPost in ps, do: role) == [:MES_OPERATOR]

    assert Enum.count(m.route_policies, &match?({"POST", _, :MesBatchPost}, &1)) == 2
    assert File.read!("docs/roles.md") =~ "`MesBatchPost`"
  end

  test "R-03: entry_modules/0 has MesCore right after Assets; fetch/1 resolves it" do
    mods = Catalog.entry_modules()
    idx = Enum.find_index(mods, &(&1 == Letflow.Modules.Assets))
    assert Enum.at(mods, idx + 1) == MesCore
    assert Catalog.fetch("mes_core") == {:ok, MesCore}
  end

  test "R-04: config.exs and test.exs list MesCore right after Assets" do
    for file <- ["config/config.exs", "config/test.exs"] do
      assert File.read!(file) =~ ~r/Letflow\.Modules\.Assets,\s*Letflow\.Modules\.MesCore/
    end
  end

  test "R-05: every dependency id resolves in the catalogue" do
    for dep <- MesCore.manifest().depends_on do
      assert {:ok, _} = Catalog.fetch(dep), dep
    end
  end

  test "R-06: docs/roles.md has a mes_core section" do
    assert File.read!("docs/roles.md") =~ "Module `mes_core`"
  end
end

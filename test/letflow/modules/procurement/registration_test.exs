defmodule Letflow.Modules.Procurement.RegistrationTest do
  @moduledoc """
  GH #3162 / REQ-544 part 1, criterion 10 (registration half) and criterion 11 (no core change)
  (spec: state/tasks/T-0745/design.md, tests T-R1..T-R3, T-NC1, T-M1): the `procurement` manifest,
  its golden rows, its matrix file, and a source scan of the module's own files.

  Reads files only; no database. `async: true`.
  """

  use ExUnit.Case, async: true

  alias Letflow.Modules.Catalog
  alias Letflow.Modules.Procurement

  @atoms [
    :ProcurementRequestWrite,
    :ProcurementRequestRead,
    :ProcurementRequestDecide,
    :ProcurementLineRecord
  ]

  test "T-R1: the manifest validates and declares exactly the four permissions" do
    manifest = Procurement.manifest()

    assert Catalog.validate(manifest) == :ok
    assert manifest.id == "procurement"
    assert Enum.sort(manifest.permissions) == Enum.sort(@atoms)
    assert manifest.role_grants == %{}
    assert manifest.depends_on == ["org", "catalog_items"]
    assert manifest.pack == nil
    assert Procurement.router() == Letflow.Modules.Procurement.Router

    assert manifest.route_policies |> Enum.map(&elem(&1, 2)) |> Enum.uniq() |> Enum.sort() ==
             Enum.sort(@atoms)
  end

  test "T-R2: the golden holds the four atoms for the two admin roles only" do
    golden = Letflow.GoldenRows.text()
    assert golden =~ ~r/^# modules: .*procurement@0\.1\.0/m

    for atom <- @atoms,
        role <-
          ~w(AGENT_RUNNER CANDIDATE PROCESS_DESIGNER PROCESS_OPERATOR TASK_WORKER TENANT_AUDITOR PLATFORM_ADMIN TENANT_ADMIN) do
      allowed = role in ~w(PLATFORM_ADMIN TENANT_ADMIN)
      assert golden =~ ~r/^#{role} #{atom} #{allowed} module:procurement /m, "#{role} #{atom}"
    end
  end

  test "LE-14: exactly TENANT_ADMIN holds ProcurementLineRecord among the tenant roles" do
    golden = Letflow.GoldenRows.text()
    manifest = Procurement.manifest()

    assert :ProcurementLineRecord in manifest.permissions
    assert manifest.role_grants == %{}
    refute Map.has_key?(manifest.role_grants, "PLATFORM_ADMIN")

    holders =
      ~r/^(\w+) ProcurementLineRecord true module:procurement (\w+)$/m
      |> Regex.scan(golden, capture: :all_but_first)
      |> Enum.map(&hd/1)

    assert Enum.sort(holders) == ["PLATFORM_ADMIN", "TENANT_ADMIN"]
    assert golden =~ ~r/^TENANT_ADMIN ProcurementLineRecord true module:procurement core$/m
    assert golden =~ ~r/^PLATFORM_ADMIN ProcurementLineRecord true module:procurement core$/m
    assert File.read!("lib/letflow/modules/procurement/procurement.ex") =~ "TENANT_ADMIN"
  end

  test "T-R3: the atoms are listed in the module's matrix file, not in the fenced matrix of docs/roles.md" do
    doc = File.read!("docs/roles.md")
    # the fenced matrix is the one block that starts after the "## Matrix" heading
    [_before_fence, rest] =
      String.split(doc, "\npermission                      PLATFORM_ADMIN", parts: 2)

    [matrix | _] = String.split(rest, "```", parts: 2)

    for atom <- @atoms do
      assert File.read!("priv/permission_matrix/modules/procurement.golden") =~ " #{atom} "
      refute matrix =~ Atom.to_string(atom)
    end
  end

  test "T-M1: the module is registered in both config files and in the catalog" do
    assert Procurement in Catalog.entry_modules()

    for file <- ["config/config.exs", "config/test.exs"] do
      assert File.read!(file) =~ "Letflow.Modules.Procurement"
    end
  end

  describe "T-NC1: no core change, one door to the documents" do
    @files Path.wildcard("lib/letflow/modules/procurement/**/*.ex")
    # Part 2: decisions.ex is the one writer of the module's own table `procurement_decisions`
    # (insert only); it writes no document table and updates or deletes nothing.
    @decision_writer "lib/letflow/modules/procurement/decisions.ex"
    # REQ-558 part 1: line_events.ex is the second writer, of `procurement_line_events` and
    # `procurement_lines` (insert only), with the same two refutes.
    @line_writer "lib/letflow/modules/procurement/line_events.ex"
    # REQ-626 part A: attachments.ex is the third writer, of `procurement_attachments` (insert only).
    @attachment_writer "lib/letflow/modules/procurement/attachments.ex"

    test "the module does not touch the engine or write document tables itself" do
      refute Enum.empty?(@files)

      for file <- @files do
        source = File.read!(file)
        refute source =~ "Letflow.Engine", file

        if file in [@decision_writer, @line_writer, @attachment_writer] do
          refute source =~ ~r/Repo\.(update|delete)/, file
          refute source =~ ~r/Repo\.insert\w*\(\s*%Document/, file
        else
          refute source =~ ~r/Repo\.(insert|update|delete)/, file
        end
      end
    end

    test "U4: the attachment table has no update or delete function and no byte row is deleted" do
      source = File.read!(@attachment_writer)
      refute source =~ ~r/\bdef(p)?\s+(update|delete|remove)\w*\(/
      refute source =~ ~r/\b(update_all|delete_all)\b/

      for file <- @files do
        refute File.read!(file) =~ ~r/delete\w*\(\s*Artifact/, file
      end
    end

    test "the size limit equals the one of Letflow.Repository.Attachments" do
      [_, limit] =
        Regex.run(
          ~r/@max_upload_bytes (\d[\d_]*)/,
          File.read!("lib/letflow/repository/attachments.ex")
        )

      [_, mine] = Regex.run(~r/@max_bytes (\d[\d_]*)/, File.read!(@attachment_writer))
      assert limit == mine
    end

    test "no file outside the module calls the purchase request operations" do
      callers =
        "lib/**/*.ex"
        |> Path.wildcard()
        |> Enum.reject(&String.starts_with?(&1, "lib/letflow/modules/procurement/"))
        |> Enum.filter(&(File.read!(&1) =~ "Procurement.PurchaseRequests"))

      assert callers == []

      callers =
        "lib/**/*.ex"
        |> Path.wildcard()
        |> Enum.reject(&String.starts_with?(&1, "lib/letflow/modules/procurement/"))
        |> Enum.filter(&(File.read!(&1) =~ "Procurement.LineEvents"))

      assert callers == []
    end
  end
end

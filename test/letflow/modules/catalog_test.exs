defmodule Letflow.Modules.CatalogTest do
  @moduledoc """
  REQ-400 AC2 — `Letflow.Modules.Catalog`'s module list/lookup in the test env,
  and AC3 — the six manifest-validation rules. See `test/specs/REQ-400.md` for
  the full rationale.

  Pure, no I/O: `Catalog` reads only compile-time `Application.compile_env/3`
  data and `Authorization.roles/0`/`permissions/0` (also pure, compile-time
  module attributes) — no `Letflow.Repo` connection is checked out, so
  `async: true` is safe.
  """

  use ExUnit.Case, async: true

  alias Letflow.Modules.Catalog

  # A manifest that passes all six validation rules on its own (mirrors the
  # real fixture's own manifest shape, design §4.2) -- each bad-manifest test
  # below overrides exactly one field to break exactly one rule.
  defp valid_manifest do
    %{
      id: "probe",
      version: "0.1.0",
      depends_on: [],
      pack: nil,
      permissions: [:ProbeRead],
      role_grants: %{TASK_WORKER: [:ProbeRead]},
      required_roles: [],
      settings_schema: nil,
      route_policies: [{"GET", "/items/:id", :ProbeRead}]
    }
  end

  describe "REQ-400 AC2 — Catalog module list and lookup" do
    test "entry_modules/0 returns the registered test-only fixtures, in config order" do
      # REQ-402 design §4.2/§9: appends FixtureDependent (depends_on
      # rejection coverage) and FixtureFailingInstall (on_install/2
      # rollback coverage, design §9 open question 1 option (a)) to
      # config/test.exs's :modules list, alongside REQ-400's original
      # Fixture entry. REQ-408 prepends Letflow.Modules.Exam (the real
      # exam module). GH 2531 (decision 0052 D3/D7) appends FixtureFkPack,
      # FixtureFkPackFailing and FixtureCtxRecorder (on_install/3 coverage), and
      # REQ-496 (GH #2530) appends FixtureManaged (the managed_by write-lock
      # fixture declaring manages_entity_types) and FixtureManagedNoPack (a
      # declared managed type with no pack, T-19), so the full list in config
      # order is (GH #2590 R1 then appends FixtureLedger and FixtureLedgerOther,
      # the registered write-handler fixtures; R4a appends FixtureLedgerRogue, the
      # misbehaving-handler negative control):
      # GH #2661 (REQ-473) adds Letflow.Modules.Org right after Exam, matching config/config.exs.
      # GH #2663 (REQ-474) adds Letflow.Modules.CatalogItems right after Org.
      # GH #3162 (REQ-544) adds Letflow.Modules.Procurement right after CatalogItems.
      # GH #3501 (REQ-625) adds Letflow.Modules.Locations right after Procurement.
      # GH #3588 (REQ-648) adds Letflow.Modules.Codes right after Locations.
      # GH #3707 (REQ-687) adds Letflow.Modules.Stock right after Codes.
      # GH #3894 (REQ-748) adds Letflow.Modules.Assets right after Stock.
      # T-1841 (MES M1) adds Letflow.Modules.MesCore right after Assets.
      # REQ-893 adds Letflow.Modules.Maintenance right after MesCore.
      # T-4404 (HR B1) adds Letflow.Modules.Hr right after Maintenance.
      assert Catalog.entry_modules() == [
               Letflow.Modules.Exam,
               Letflow.Modules.Org,
               Letflow.Modules.CatalogItems,
               Letflow.Modules.Procurement,
               Letflow.Modules.Locations,
               Letflow.Modules.Codes,
               Letflow.Modules.Stock,
               Letflow.Modules.Assets,
               Letflow.Modules.MesCore,
               Letflow.Modules.Maintenance,
               Letflow.Modules.Hr,
               # T-1641: QA-only demo module, test list only.
               Letflow.Modules.RuntimeDemo,
               Letflow.Modules.Fixture,
               Letflow.Modules.FixtureDependent,
               Letflow.Modules.FixtureFailingInstall,
               Letflow.Modules.FixtureFkPack,
               Letflow.Modules.FixtureFkPackFailing,
               Letflow.Modules.FixtureCtxRecorder,
               Letflow.Modules.FixtureManaged,
               Letflow.Modules.FixtureManagedNoPack,
               Letflow.Modules.FixtureLedger,
               Letflow.Modules.FixtureLedgerOther,
               Letflow.Modules.FixtureLedgerRogue,
               # REQ-518: scope declarations fixture
               Letflow.Modules.FixtureScoped,
               # GH #2540
               Letflow.Modules.FixtureDdlFailing,
               # REQ-574
               Letflow.Modules.FixturePoints,
               # REQ-684
               Letflow.Modules.FixtureLedgerPost,
               # REQ-758
               Letflow.Modules.FixtureXpostOwner,
               # REQ-711
               Letflow.Modules.FixtureLedgerStorage,
               # REQ-636
               Letflow.Modules.FixtureRefTargets,
               # REQ-773
               Letflow.Modules.FixtureDataStep
             ]
    end

    test "fetch/1 looks the fixture up by its id string" do
      assert Catalog.fetch("fixture") == {:ok, Letflow.Modules.Fixture}
    end

    test "fetch/1 returns {:error, :not_found} for an unregistered id" do
      assert Catalog.fetch("does-not-exist") == {:error, :not_found}
    end

    test "config/config.exs registers exactly [Exam, Org, CatalogItems, Procurement, Locations, Codes, Stock, Assets, MesCore, Maintenance]" do
      # REQ-408 added Letflow.Modules.Exam to config/config.exs; the test
      # env (config/test.exs) adds the fixture modules for test coverage.
      config_source = File.read!(Path.join([File.cwd!(), "config", "config.exs"]))

      assert config_source =~
               ~r/config :letflow, :modules, \[\s*Letflow\.Modules\.Exam,\s*Letflow\.Modules\.Org,\s*Letflow\.Modules\.CatalogItems,\s*Letflow\.Modules\.Procurement,\s*Letflow\.Modules\.Locations,\s*Letflow\.Modules\.Codes,\s*Letflow\.Modules\.Stock,\s*Letflow\.Modules\.Assets,\s*Letflow\.Modules\.MesCore,\s*Letflow\.Modules\.Maintenance,\s*Letflow\.Modules\.Hr\s*\]/
    end
  end

  describe "REQ-400 AC3 — manifest validation, six deliberately-bad inline manifests" do
    test "rejects a role_grants key not in Authorization.roles/0" do
      manifest = %{valid_manifest() | role_grants: %{NOT_A_ROLE: [:ProbeRead]}}

      assert Catalog.validate(manifest) == {:error, {:unknown_role, :NOT_A_ROLE}}
    end

    test "rejects a role_grants value not in the module's own permissions" do
      manifest = %{valid_manifest() | role_grants: %{TASK_WORKER: [:NotDeclared]}}

      assert Catalog.validate(manifest) ==
               {:error, {:ungranted_permission_declared, :NotDeclared}}
    end

    test "rejects a permissions atom that collides with a core permission" do
      # role_grants cleared so this manifest isolates rule 3 -- otherwise
      # rule 2 (:ungranted_permission_declared) would fire first, since
      # role_grants still points at the now-removed :ProbeRead permission.
      manifest = %{valid_manifest() | permissions: [:InstancesRead], role_grants: %{}}

      assert Catalog.validate(manifest) ==
               {:error, {:core_permission_collision, :InstancesRead}}
    end

    test "rejects a depends_on id that is not registered" do
      manifest = %{valid_manifest() | depends_on: ["nonexistent"]}

      assert Catalog.validate(manifest) ==
               {:error, {:unknown_dependency, "nonexistent"}}
    end

    test "rejects a duplicate module id" do
      manifest_a = %{valid_manifest() | id: "dup"}
      manifest_b = %{valid_manifest() | id: "dup"}

      # Both distinct manifests are passed in the known set (design §3.2 rule
      # 5's "pair appended" shape) -- passing only [manifest_b] would let
      # validate_unique_id/2 mistake manifest_b's matching id for "manifest_a
      # already counted", undercounting the real duplicate.
      assert Catalog.validate(manifest_a, [manifest_a, manifest_b]) ==
               {:error, {:duplicate_module_id, "dup"}}
    end

    test "rejects a route_policies entry whose permission is undeclared" do
      manifest = %{valid_manifest() | route_policies: [{"GET", "/x", :NotDeclared}]}

      assert Catalog.validate(manifest) ==
               {:error, {:undeclared_route_permission, :NotDeclared}}
    end

    test "returns :ok for every module the real Catalog lists" do
      manifests = Catalog.all_manifests()

      assert manifests != []

      for manifest <- manifests do
        assert Catalog.validate(manifest) == :ok,
               "expected #{inspect(manifest.id)}'s manifest to pass validation"
      end
    end

    # REQ-401 §1a regression: Authorization.permissions/0 now folds every
    # registered module's own permissions (including the manifest under
    # test) into its result, so validate_no_core_permission_collision/1 was
    # repointed to Authorization.core_permissions/0 -- a closed, core-only
    # list that never contains a module's own atoms. This proves the check
    # still catches a GENUINE core collision after being repointed, not just
    # that it stopped false-flagging every module against itself.
    test "still rejects a permissions atom that collides with a real core permission, after the core_permissions/0 repoint" do
      manifest = %{valid_manifest() | permissions: [:DefinitionsRead], role_grants: %{}}

      assert Catalog.validate(manifest) ==
               {:error, {:core_permission_collision, :DefinitionsRead}}
    end
  end

  # REQ-496 (GH #2530) design §2.3 rule 7 and §9 T-19: the optional manages_entity_types key.
  describe "REQ-496 T-19 — manages_entity_types (rule 7)" do
    test "accepts the key absent, an empty list, and distinct names in the managed-name format" do
      assert Catalog.validate(valid_manifest()) == :ok
      assert Catalog.validate(Map.put(valid_manifest(), :manages_entity_types, [])) == :ok

      assert Catalog.validate(
               Map.put(valid_manifest(), :manages_entity_types, ["org_unit", "catalog_uom"])
             ) == :ok
    end

    test "rejects a value that is not a list" do
      for value <- ["org_unit", :org_unit, %{"org_unit" => true}, nil] do
        assert Catalog.validate(Map.put(valid_manifest(), :manages_entity_types, value)) ==
                 {:error, {:invalid_manages_entity_types, value}}
      end
    end

    test "rejects an empty string, a name outside the format, a non-string and a duplicate" do
      for names <- [
            [""],
            ["Org Unit"],
            ["org-unit"],
            ["1org"],
            [String.duplicate("a", 65)],
            [:org_unit],
            ["org_unit", "org_unit"]
          ] do
        assert Catalog.validate(Map.put(valid_manifest(), :manages_entity_types, names)) ==
                 {:error, {:invalid_manages_entity_types, names}},
               inspect(names)
      end
    end

    test "the registered managed fixtures declare valid lists" do
      assert Catalog.validate(Letflow.Modules.FixtureManaged.manifest()) == :ok
      assert Catalog.validate(Letflow.Modules.FixtureManagedNoPack.manifest()) == :ok
    end
  end

  # GH #2586 / REQ-498 (design gh2586-permission-matrix-golden.md section 7 and section
  # 13 C1-C6): rule 8, the optional widens_grants key, and rule 9, one permission atom per
  # module.
  # T-2239 / D-161: rule 8b, the optional grants_widening key (a signed widening of a baseline role).
  describe "T-2239 grants_widening (rule 8b)" do
    defp with_widening(entries), do: Map.put(valid_manifest(), :grants_widening, entries)

    test "GW1: absent, empty and one exact well-formed entry are valid" do
      assert Catalog.validate(valid_manifest()) == :ok
      assert Catalog.validate(with_widening([])) == :ok

      assert Catalog.validate(with_widening([{:TASK_WORKER, :ProbeRead, "0.1.0", "D-161"}])) ==
               :ok
    end

    test "GW2: each malformed shape is rejected with the whole value" do
      for value <- [
            :not_a_list,
            ["x"],
            [{:TASK_WORKER, :ProbeRead}],
            [{:NOT_A_ROLE, :ProbeRead, "0.1.0", "D-161"}],
            [{:TASK_WORKER, "ProbeRead", "0.1.0", "D-161"}],
            [{:TASK_WORKER, :Other, "0.1.0", "D-161"}],
            [{:CANDIDATE, :ProbeRead, "0.1.0", "D-161"}],
            [{:TASK_WORKER, :ProbeRead, :v, "D-161"}],
            [{:TASK_WORKER, :ProbeRead, "0.1.0", "decision"}],
            [
              {:TASK_WORKER, :ProbeRead, "0.1.0", "D-161"},
              {:TASK_WORKER, :ProbeRead, "0.1.0", "D-161"}
            ]
          ] do
        assert Catalog.validate(with_widening(value)) ==
                 {:error, {:invalid_grants_widening, value}},
               inspect(value)
      end
    end
  end

  describe "GH 2586 widens_grants (rule 8)" do
    test "C1: absent, empty, a known role, and an atom outside the manifest's own permissions are valid" do
      assert Catalog.validate(valid_manifest()) == :ok
      assert Catalog.validate(Map.put(valid_manifest(), :widens_grants, [])) == :ok

      assert Catalog.validate(
               Map.put(valid_manifest(), :widens_grants, [{:TASK_WORKER, :FixtureRead}])
             ) ==
               :ok

      assert Catalog.validate(
               Map.put(valid_manifest(), :widens_grants, [{:CANDIDATE, :GoneAtom}])
             ) ==
               :ok
    end

    test "C2: an unknown role is rejected" do
      assert Catalog.validate(Map.put(valid_manifest(), :widens_grants, [{:NOT_A_ROLE, :X}])) ==
               {:error, {:unknown_widens_grants_role, :NOT_A_ROLE}}
    end

    test "C3: a non-atom permission is rejected" do
      assert Catalog.validate(Map.put(valid_manifest(), :widens_grants, [{:TASK_WORKER, "X"}])) ==
               {:error, {:invalid_widens_grants_permission, "X"}}
    end

    test "C4: a non-list value and a non-2-tuple element are rejected with the whole value" do
      for value <- [:not_a_list, [:TASK_WORKER], [{:TASK_WORKER, :X, :Y}], %{TASK_WORKER: :X}] do
        assert Catalog.validate(Map.put(valid_manifest(), :widens_grants, value)) ==
                 {:error, {:invalid_widens_grants, value}},
               inspect(value)
      end
    end

    test "C5: every registered manifest still validates" do
      for manifest <- Catalog.all_manifests() do
        assert Catalog.validate(manifest) == :ok, manifest.id
      end
    end
  end

  describe "GH 2586 one permission atom per module (rule 9)" do
    test "C6: an atom declared by another module of the known set is rejected; the real set passes" do
      manifest_a = %{valid_manifest() | id: "a", permissions: [:OwnA, :SharedX], role_grants: %{}}

      manifest_b = %{
        valid_manifest()
        | id: "b",
          permissions: [:SharedX],
          role_grants: %{},
          route_policies: []
      }

      manifest_a = %{manifest_a | route_policies: []}

      assert Catalog.validate(manifest_a, [manifest_a, manifest_b]) ==
               {:error, {:permission_declared_by_other_module, :SharedX, "b"}}

      assert Catalog.validate(manifest_a, [manifest_a]) == :ok

      for manifest <- Catalog.all_manifests() do
        assert Catalog.validate(manifest, Catalog.all_manifests()) == :ok
      end
    end
  end

  describe "GH #2581 R-08 — managed_name_declarations/0" do
    test "maps every declared managed name to its module, all in the managed-name format" do
      declarations = Catalog.managed_name_declarations()

      assert declarations["fxm_site"] == "fixture_managed"

      for module <- Catalog.entry_modules(),
          name <- Map.get(module.manifest(), :manages_entity_types, []) do
        assert Map.has_key?(declarations, name)
        assert Letflow.Entities.ManagedTypes.managed_name?(name)
      end
    end
  end

  describe "rule 13 (REQ-574): extension points" do
    alias Letflow.Modules.ManifestHash

    defp ext_point(name, overrides \\ %{}) do
      Map.merge(
        %{
          "name" => name,
          "kind" => "script_step",
          "site" => %{"definition" => "d1", "node_id" => "n1", "position" => "after"},
          "input" => ["amount"],
          "returns" => %{"ok" => "boolean"}
        },
        overrides
      )
    end

    defp with_points(points), do: Map.put(valid_manifest(), :extension_points, points)

    test "E1: a duplicate point name is refused and named" do
      assert Catalog.validate(with_points([ext_point("p1"), ext_point("p2"), ext_point("p1")])) ==
               {:error, {:duplicate_extension_point, "p1"}}
    end

    test "E2: a kind other than script_step is refused" do
      assert Catalog.validate(with_points([ext_point("p1", %{"kind" => "entity_write"})])) ==
               {:error, {:unknown_extension_point_kind, "entity_write"}}
    end

    test "E3: a name outside the format is refused" do
      points = [ext_point("Bad-Name")]

      assert Catalog.validate(with_points(points)) ==
               {:error, {:invalid_extension_points, points}}
    end

    test "E4: a position other than after is refused" do
      site = %{"definition" => "d1", "node_id" => "n1", "position" => "before"}
      points = [ext_point("p1", %{"site" => site})]

      assert Catalog.validate(with_points(points)) ==
               {:error, {:invalid_extension_points, points}}
    end

    test "E5: a missing site key, or a missing site, is refused" do
      no_node = [ext_point("p1", %{"site" => %{"definition" => "d1", "position" => "after"}})]

      assert Catalog.validate(with_points(no_node)) ==
               {:error, {:invalid_extension_points, no_node}}

      no_site = [ext_point("p1") |> Map.delete("site")]

      assert Catalog.validate(with_points(no_site)) ==
               {:error, {:invalid_extension_points, no_site}}
    end

    test "E6: a non-list value is refused" do
      assert Catalog.validate(with_points(%{})) == {:error, {:invalid_extension_points, %{}}}
    end

    test "E7: a valid list of two distinct points is accepted" do
      assert Catalog.validate(with_points([ext_point("p1"), ext_point("p2")])) == :ok
    end

    test "E8: rule 12 runs first and wins over a duplicate point name" do
      manifest =
        with_points([ext_point("p1"), ext_point("p1")])
        |> Map.put(:document_org_resolver, NotAModule)

      assert {:error, {:invalid_document_org_resolver, NotAModule}} = Catalog.validate(manifest)
    end

    test "E9: absent and [] agree, the prod modules stay valid, the hash ignores the key" do
      assert Catalog.validate(valid_manifest()) == :ok
      assert Catalog.validate(with_points([])) == :ok

      prod = [
        Letflow.Modules.Exam,
        Letflow.Modules.Org,
        Letflow.Modules.CatalogItems,
        Letflow.Modules.Procurement,
        Letflow.Modules.Locations,
        Letflow.Modules.Codes,
        Letflow.Modules.Stock,
        Letflow.Modules.Assets,
        Letflow.Modules.MesCore,
        Letflow.Modules.Maintenance
      ]

      for module <- prod do
        manifest = module.manifest()
        refute Map.has_key?(manifest, :extension_points)
        assert Catalog.validate(manifest) == :ok
      end

      base = valid_manifest()

      assert ManifestHash.compute(with_points([ext_point("p1"), ext_point("p2")])) ==
               ManifestHash.compute(base)
    end

    test "E10: a trailing-newline name and a non-binary kind are invalid shapes" do
      newline = [ext_point("p1\n")]

      assert Catalog.validate(with_points(newline)) ==
               {:error, {:invalid_extension_points, newline}}

      atom_kind = [ext_point("p1", %{"kind" => :script_step})]

      assert Catalog.validate(with_points(atom_kind)) ==
               {:error, {:invalid_extension_points, atom_kind}}
    end
  end
end

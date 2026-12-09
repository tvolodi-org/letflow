defmodule Letflow.PlatformFunctions.CatalogTest do
  @moduledoc """
  The COMPILED platform function catalogue (T-2588, "Register a tenant" pilot, gap
  G2; decision record `docs/migration/decisions/0094-platform-call-authority.md`,
  decision (a)).

  The catalogue is code: an entry exists only if it is compiled into the build,
  and there is no write route and no run-time registration. This test pins what
  a caller of the read route sees: the closed list of entries, the platform
  family hidden from anybody outside the platform tenant (INV-10), and the shape
  of the entry map the response body is built from.

  The entry map is pinned by its EXACT key set, because the response is a wire
  contract: the key composition of an entry travels under `idempotency_inputs`
  (the input names that make a repeat the same call), never under the name of
  the CALLER's idempotency key -- that key belongs to `Letflow.Idempotency`
  alone, and the AC5 guard of `test/letflow/idempotency_test.exs` scans every
  source file for it.

  D-204 (the module-process conversion, section 1.2) adds the MODULE FAMILY:
  the entries a module's own write handlers derive. The one converted handler
  of the test-only fixture module is the worked example here; the derivation
  itself is proved in `module_family_test.exs` and the tenant rule in
  `module_tenant_rule_test.exs`.

  No database: the catalogue is compiled into the build, so nothing here needs a
  tenant. `async: true` is safe.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.PlatformFunctions.Catalog
  alias Letflow.PlatformFunctions.Entry

  # T-2589 (gap G1a) adds the registration family's entry: the catalogue is the
  # closed list of names a definition may call, and the registration family's
  # `platform.validate_registration` joins the tenant family's chain.
  # T-3021 (BP-PLATFORM-14 PROMOTE-1) adds the definition family's two entries:
  # the promotion of a tested process definition into another tenant.
  # T-3022 (BP-PLATFORM-12 G1) adds the problem report family's two entries: the
  # platform owner reads the report of the owner inbox and checks that it is closed.
  @entries [
    "platform.validate_registration",
    "tenant.validate",
    "tenant.derive_hostname",
    "tenant.create",
    "tenant.provision",
    "tenant.provision_realm_and_invite",
    "tenant.record_lifecycle",
    "tenant.record_onboarding",
    "tenant.bind_realm",
    "tenant.grant_first_admins",
    "tenant.install_default_modules",
    "tenant.notify_admin",
    "tenant.suspend",
    "tenant.reactivate",
    "tenant.purge",
    "tenant.set_script_policy",
    "definition.promote_check",
    "definition.promote",
    "problem_report.read",
    "problem_report.require_closed"
  ]

  # T-3048 (D-204 P4): the CORE family, the two calls of the four-eyes gateway. No permission,
  # no tenant rule, called by `module_call` only; the read route's list does not show them.
  @core_entries ["approval.four_eyes_required", "approval.record_self_approval"]

  # The permission of each family: the tenant family and the registration family
  # manage tenants, the definition family manages promotions (T-3021), the problem
  # report family manages the owner inbox (T-3022).
  @permissions [:TenantsManage, :PromotionsManage, :ProblemReportsManage]
  # D-204 (the module-process conversion, section 1.2): the MODULE FAMILY of
  # the catalogue. Its entries are DERIVED from a module's own write handlers,
  # never written by hand, and they carry the module's own id as their family.
  # The converted handlers of the test-only fixture module are the worked
  # examples; a production build has none yet, so the catalogue of a build
  # without a converted module is the catalogue it was before.
  #
  # T-3455 (the 0094 amendment of 2026-11-30): `record_task_output` is the
  # THIRD converted handler of the fixture module: it reads the SAVED
  # completion values of an earlier human task of its own instance, so the
  # definition's args carry no person value.
  @module_entries [
    "fixture_ledger_post.plain",
    "fixture_ledger_post.post_alpha",
    "fixture_ledger_post.record_task_output",
    # T-3023: the maintenance work order (permission `MaintenanceOrderManage`).
    "maintenance.record_closed",
    "maintenance.record_done",
    # T-3095: the first converted handler of a real module (permission `StockPost`).
    "stock.prepare_writeoff"
  ]

  @entry_map_keys [
    "family",
    "idempotency_inputs",
    "inputs",
    "name",
    "outputs",
    "permission",
    "platform_tenant_only",
    "side_effects",
    "version"
  ]

  describe "the compiled catalogue" do
    test "it holds exactly the tenant family's chain, the registration, definition and problem report families, the core family and the module family" do
      assert Catalog.names() == Enum.sort(@entries ++ @core_entries ++ @module_entries)
    end

    test "T-3048 a CORE entry has no permission, and the list does not show it" do
      for name <- @core_entries do
        {:ok, entry} = Catalog.fetch(name)

        assert entry.family == :core
        assert entry.permission == nil
        assert entry.platform_tenant_only == false
        refute name in Enum.map(Catalog.list(platform_tenant?: true), & &1.name)
      end

      refute nil in Catalog.permission_atoms()
    end

    test "every PLATFORM entry needs the platform atom and runs only in the platform tenant" do
      assert Catalog.permission_atoms() ==
               Enum.sort([:FxlpPost, :MaintenanceOrderManage, :StockPost | @permissions])

      for name <- @entries do
        {:ok, entry} = Catalog.fetch(name)

        assert entry.permission in @permissions
        assert entry.platform_tenant_only == true
        assert entry.family == :platform
      end
    end

    test "D-204-P1 a MODULE entry carries the module's own id and its own permission" do
      {:ok, entry} = Catalog.fetch("fixture_ledger_post.post_alpha")

      assert entry.family == "fixture_ledger_post"
      assert entry.permission == :FxlpPost
      assert entry.platform_tenant_only == false
    end

    test "a name outside the catalogue is not found" do
      assert {:error, :not_found} = Catalog.fetch("tenant.not_in_the_catalogue")
    end

    test "a caller outside the platform tenant sees no PLATFORM entry at all" do
      assert Enum.map(Catalog.list(platform_tenant?: false), & &1.name) == @module_entries

      assert length(Catalog.list(platform_tenant?: true)) ==
               length(@entries) + length(@module_entries)
    end
  end

  describe "the entry map (the read route's response body)" do
    test "its keys are exactly the contract" do
      {:ok, entry} = Catalog.fetch("tenant.create")
      map = Catalog.entry_map(entry)

      assert map |> Map.keys() |> Enum.sort() == @entry_map_keys
    end

    test "no atom leaks: the permission and the source classes are strings" do
      {:ok, entry} = Catalog.fetch("tenant.create")
      map = Catalog.entry_map(entry)

      assert map["permission"] == "TenantsManage"
      assert map["platform_tenant_only"] == true

      for input <- map["inputs"] do
        assert is_binary(input["type"])
        assert is_binary(input["source_class"])
      end

      for effect <- map["side_effects"] do
        assert is_binary(effect["class"])
      end
    end

    test "the key composition travels as the input names that make a repeat the same call" do
      {:ok, entry} = Catalog.fetch("tenant.create")
      map = Catalog.entry_map(entry)

      assert map["idempotency_inputs"] == ["slug"]
    end

    test "a write-like entry never takes a write-like input from a person" do
      {:ok, entry} = Catalog.fetch("tenant.create")

      assert Entry.write_like?(entry)
      assert Enum.all?(entry.inputs, &(&1.source_class != :person))
    end

    test "catalogue validation refuses a write-like entry with a person input" do
      entry = entry_with_source(:person, :write_tenant_registry)

      assert_raise RuntimeError, ~r/write-like.*:person/, fn ->
        Entry.validate_catalogue!([entry])
      end
    end

    test "only the script policy call is scoped to its instance, unpublished (T-3504)" do
      scope = Entry.instance_scope()

      scoped =
        for e <- Catalog.list(platform_tenant?: true), scope in e.idempotency_key, do: e

      assert [%Entry{name: "tenant.set_script_policy"} = entry] = scoped
      assert Catalog.entry_map(entry)["idempotency_inputs"] == ["tenant_id", "setting", "value"]
    end

    test "catalogue validation still allows a person input on a read-only entry" do
      assert Entry.validate_catalogue!([entry_with_source(:person, :read)]) == :ok
    end
  end

  defp entry_with_source(source_class, side_effect_class) do
    %Entry{
      name: "example.call",
      family: :platform,
      version: "1.0.0",
      inputs: [
        %Entry.Input{
          name: "value",
          type: :string,
          required: true,
          source_class: source_class
        }
      ],
      outputs: [],
      permission: :TenantsManage,
      side_effects: [
        %Entry.SideEffect{text: "an example side effect", class: side_effect_class}
      ],
      idempotency_key: ["value"],
      platform_tenant_only: true
    }
  end
end

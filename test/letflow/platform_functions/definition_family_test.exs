defmodule Letflow.PlatformFunctions.DefinitionFamilyTest do
  @moduledoc """
  The definition family's catalogue entries (T-3021, BP-PLATFORM-14 PROMOTE-1; the
  design record `docs/design-bp-platform-14.md` section 3): the DECLARATION of
  `definition.promote_check` and `definition.promote`.

  The entries are what a designer reads and what the activation fence checks
  against, so their shape is pinned here: the names, the typed inputs and their
  source classes, the typed outputs, the permission, the side effects and the
  idempotency keys.

  No database: the catalogue is compiled into the build.
  """

  use ExUnit.Case, async: true

  @moduletag :unit

  alias Letflow.PlatformFunctions.Catalog
  alias Letflow.PlatformFunctions.DefinitionFamily
  alias Letflow.PlatformFunctions.Entry
  alias Letflow.PlatformFunctions.Registry

  setup do
    [check, promote] = DefinitionFamily.entries()
    %{check: check, promote: promote}
  end

  test "the family declares the two entries of the promotion, in chain order", %{
    check: check,
    promote: promote
  } do
    assert check.name == "definition.promote_check"
    assert promote.name == "definition.promote"
    assert check.family == :platform
    assert promote.family == :platform
    assert check.version == "1"
    assert promote.version == "1"
  end

  test "both entries are in the compiled catalogue, with a body", %{
    check: check,
    promote: promote
  } do
    assert {:ok, ^check} = Catalog.fetch("definition.promote_check")
    assert {:ok, ^promote} = Catalog.fetch("definition.promote")

    assert {:ok, {Letflow.PlatformFunctions.Impl.DefinitionPromoteCheck, :run, 1}} =
             Registry.fetch("definition.promote_check")

    assert {:ok, {Letflow.PlatformFunctions.Impl.DefinitionPromote, :run, 1}} =
             Registry.fetch("definition.promote")
  end

  test "both entries need the promotion atom and run only in the platform tenant", %{
    check: check,
    promote: promote
  } do
    assert check.permission == :PromotionsManage
    assert promote.permission == :PromotionsManage
    assert check.platform_tenant_only == true
    assert promote.platform_tenant_only == true
  end

  test "the check reads the three start values and answers the four outputs", %{check: check} do
    assert Enum.map(check.inputs, &{&1.name, &1.type, &1.required, &1.source_class}) == [
             {"source_tenant_id", :uuid, true, :start},
             {"target_tenant_id", :uuid, true, :start},
             {"process_key", :string, true, :start}
           ]

    assert Enum.map(check.outputs, &{&1.name, &1.type}) == [
             {"source_version", :string},
             {"plan_digest", :string},
             {"plan_entry_count", :integer},
             {"target_active_version", :string}
           ]
  end

  test "the write reads the same three plus the approved version, and answers two outputs", %{
    promote: promote
  } do
    assert Enum.map(promote.inputs, &{&1.name, &1.type, &1.required, &1.source_class}) == [
             {"source_tenant_id", :uuid, true, :start},
             {"target_tenant_id", :uuid, true, :start},
             {"process_key", :string, true, :start},
             {"source_version", :string, true, :step}
           ]

    assert Enum.map(promote.outputs, &{&1.name, &1.type}) == [
             {"promoted_definition_id", :uuid},
             {"promoted_version", :string}
           ]
  end

  test "the check is a read and the write is write-like: no entry of the family takes a person input",
       %{check: check, promote: promote} do
    assert Enum.map(check.side_effects, & &1.class) == [:read]
    refute Entry.write_like?(check)

    assert Enum.map(promote.side_effects, & &1.class) == [:write_tenant_registry]
    assert Entry.write_like?(promote)

    for entry <- [check, promote] do
      assert Enum.all?(entry.inputs, &(&1.source_class != :person))
    end
  end

  test "the idempotency keys are the values that make the same call the same call", %{
    check: check,
    promote: promote
  } do
    assert check.idempotency_key == ["source_tenant_id", "target_tenant_id", "process_key"]
    assert promote.idempotency_key == ["target_tenant_id", "process_key", "source_version"]
  end
end

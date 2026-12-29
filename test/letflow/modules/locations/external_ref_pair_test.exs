Code.require_file("locations_fixture.exs", __DIR__)

defmodule Letflow.Modules.Locations.ExternalRefPairTest do
  @moduledoc """
  GH #3810 / REQ-734 criteria 1 to 3: the both-or-neither rule of the external reference pair in
  `lib/letflow/modules/locations/tree.ex` (`create_node/3`, `update_node/4`).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Letflow.LocationsFixture

  alias Letflow.Audit.Entry
  alias Letflow.Modules.Locations
  alias Letflow.Repo

  setup do
    {:ok, installed_tenant!("gh3810-pair")}
  end

  defp opts(extra \\ %{}),
    do: Map.merge(%{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}, extra)

  defp attrs(code, extra),
    do: Map.merge(%{"code" => code, "name" => "N #{code}", "node_kind" => "zone"}, extra)

  defp mk!(schema, code, extra) do
    {:ok, node} = Locations.create_node(schema, attrs(code, extra), opts())
    node
  end

  defp counts(schema) do
    %{rows: [[nodes]]} =
      Repo.query!(~s|SELECT count(*) FROM "#{schema}"."entity_location_node"|)

    audits =
      Repo.aggregate(from(a in Entry, where: a.action == "location_node.created"), :count,
        prefix: schema
      )

    {nodes, audits}
  end

  defp pair(schema, id) do
    {:ok, node} = Locations.lookup(schema, id)
    Map.take(node, ["external_ref_system", "external_ref_id"])
  end

  describe "criterion 1: the pair rule at create" do
    test "a half, a blank or a non-text value is refused and nothing is written", %{
      schema: schema
    } do
      mk!(schema, "BASE", %{})
      before = counts(schema)

      for {extra, field} <- [
            {%{"external_ref_system" => "erp"}, "external_ref_id"},
            {%{"external_ref_id" => "7"}, "external_ref_system"},
            {%{"external_ref_system" => "erp", "external_ref_id" => nil}, "external_ref_id"},
            {%{"external_ref_system" => "  ", "external_ref_id" => "7"}, "external_ref_system"},
            {%{"external_ref_system" => "erp", "external_ref_id" => 7}, "external_ref_id"},
            {%{"external_ref_system" => 1, "external_ref_id" => 7}, "external_ref_system"}
          ] do
        assert {:error, {:field_invalid, ^field}} =
                 Locations.create_node(schema, attrs("HALF", extra), opts()),
               inspect(extra)

        assert counts(schema) == before, inspect(extra)
      end
    end

    test "both set and both absent are accepted and read back", %{schema: schema} do
      both = mk!(schema, "BOTH", %{"external_ref_system" => "erp", "external_ref_id" => "7"})

      assert pair(schema, both["record_id"]) ==
               %{"external_ref_system" => "erp", "external_ref_id" => "7"}

      neither = mk!(schema, "NONE", %{})
      assert pair(schema, neither["record_id"]) == %{}

      nils = mk!(schema, "NILS", %{"external_ref_system" => nil, "external_ref_id" => nil})
      assert pair(schema, nils["record_id"]) == %{}
    end
  end

  describe "criterion 2: the refusal order at create" do
    @half %{"external_ref_system" => "erp"}

    test "parent, key and segment refusals come before the pair check", %{schema: schema} do
      assert {:error, :parent_not_found} =
               Locations.create_node(
                 schema,
                 attrs("O1", Map.put(@half, "parent_id", Ecto.UUID.generate())),
                 opts()
               )

      assert {:error, {:field_not_allowed, "zzz"}} =
               Locations.create_node(schema, attrs("O2", Map.put(@half, "zzz", 1)), opts())

      assert {:error, {:field_invalid, "segment"}} =
               Locations.create_node(
                 schema,
                 attrs("O3", Map.put(@half, "segment", "a-b")),
                 opts()
               )
    end

    test "the pair check comes before the address pattern", %{schema: schema} do
      assert {:error, {:field_invalid, "external_ref_id"}} =
               Locations.create_node(
                 schema,
                 attrs("O4", Map.put(@half, "address", "Z1")),
                 opts(%{address_pattern: :segments})
               )
    end
  end

  describe "criterion 3: the pair rule at update" do
    setup %{schema: schema} do
      node = mk!(schema, "U1", %{"external_ref_system" => "erp", "external_ref_id" => "1"})
      %{id: node["record_id"]}
    end

    test "clearing or blanking one half is refused and the old pair stays", %{
      schema: schema,
      id: id
    } do
      for {change, field} <- [
            {%{"external_ref_id" => nil}, "external_ref_id"},
            {%{"external_ref_system" => nil}, "external_ref_system"},
            {%{"external_ref_system" => " "}, "external_ref_system"},
            {%{"external_ref_id" => 7}, "external_ref_id"}
          ] do
        assert {:error, {:field_invalid, ^field}} =
                 Locations.update_node(schema, id, change, opts()),
               inspect(change)

        assert pair(schema, id) == %{"external_ref_system" => "erp", "external_ref_id" => "1"}
      end
    end

    test "both nil clears the pair; a new pair is accepted", %{schema: schema, id: id} do
      new = %{"external_ref_system" => "erp2", "external_ref_id" => "2"}
      assert {:ok, _} = Locations.update_node(schema, id, new, opts())
      assert pair(schema, id) == new

      cleared = %{"external_ref_system" => nil, "external_ref_id" => nil}
      assert {:ok, _} = Locations.update_node(schema, id, cleared, opts())
      assert pair(schema, id) == %{}
    end

    test "a row stored with one half is not checked until an update names the pair", %{
      schema: schema,
      id: parent_id
    } do
      old =
        create!(
          schema,
          "location_node",
          values("location_node", "OLD", %{"external_ref_system" => "erp"})
        ).record_id

      assert {:ok, %{"name" => "Renamed"}} =
               Locations.update_node(schema, old, %{"name" => "Renamed"}, opts())

      assert {:ok, _} = Locations.move_node(schema, old, parent_id, opts())

      assert {:error, {:field_invalid, "external_ref_id"}} =
               Locations.update_node(schema, old, %{"external_ref_system" => "erp2"}, opts())

      assert pair(schema, old) == %{"external_ref_system" => "erp"}
      assert {:ok, %{"active" => false}} = Locations.retire_node(schema, old, opts())
    end
  end
end

Code.require_file("locations_fixture.exs", __DIR__)

defmodule Letflow.Modules.Locations.LookupByAddressTest do
  @moduledoc """
  GH #3810 / REQ-734 criteria 5 to 8: `Letflow.Modules.Locations.lookup_by_address/2` in
  `lib/letflow/modules/locations/locations.ex`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Letflow.LocationsFixture

  alias Letflow.Entities.Record.Latest
  alias Letflow.Modules.Locations
  alias Letflow.Repo

  @source Path.join([File.cwd!(), "lib", "letflow", "modules", "locations", "locations.ex"])

  setup do
    {:ok, installed_tenant!("gh3810-addr")}
  end

  defp opts(extra \\ %{}),
    do: Map.merge(%{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}, extra)

  defp mk!(schema, code, extra, o \\ %{}) do
    attrs = Map.merge(%{"code" => code, "name" => "N #{code}", "node_kind" => "zone"}, extra)
    {:ok, node} = Locations.create_node(schema, attrs, opts(o))
    node
  end

  defp rows(schema),
    do: Repo.all(from(r in Latest, order_by: r.record_id), prefix: schema)

  describe "criterion 5: found" do
    test "a free address and a composed one give the map of lookup/2", %{schema: schema} do
      free = mk!(schema, "F1", %{"address" => "Z1-A03-R2"})

      parent = mk!(schema, "P", %{"segment" => "Z2"}, %{address_pattern: :segments})

      composed =
        mk!(
          schema,
          "C",
          %{"segment" => "A01", "parent_id" => parent["record_id"]},
          %{address_pattern: :segments}
        )

      assert composed["address"] == "Z2-A01"

      for node <- [free, composed] do
        {:ok, by_id} = Locations.lookup(schema, node["record_id"])
        assert Locations.lookup_by_address(schema, node["address"]) == {:ok, by_id}
      end
    end

    test "a retired node is returned with active false", %{schema: schema} do
      node = mk!(schema, "R1", %{"address" => "RET-1"})
      {:ok, _} = Locations.retire_node(schema, node["record_id"], opts())

      assert {:ok, %{"active" => false, "record_id" => id}} =
               Locations.lookup_by_address(schema, "RET-1")

      assert id == node["record_id"]
    end
  end

  describe "criterion 6: not found, never a raise" do
    test "inexact, non-text, soft-deleted and bad-prefix inputs", %{schema: schema} do
      mk!(schema, "UP", %{"address" => "Z1-A03"})
      mk!(schema, "NOADDR", %{})

      gone =
        create!(
          schema,
          "location_node",
          values("location_node", "GONE", %{"address" => "GONE-1"})
        )

      :ok = delete!(schema, gone)

      for address <- [
            "NOPE",
            "Z1-A03 ",
            "z1-a03",
            "",
            nil,
            7,
            "GONE-1",
            <<255, 254>>,
            "Z1" <> <<0>>
          ] do
        assert Locations.lookup_by_address(schema, address) == {:error, :not_found},
               inspect(address)
      end

      for prefix <- [nil, 7, :public, "tenant_does_not_exist", "public"] do
        assert Locations.lookup_by_address(prefix, "Z1-A03") == {:error, :not_found},
               inspect(prefix)
      end
    end

    test "INV-7: a SQL fragment as address is only a text that no node has", %{schema: schema} do
      mk!(schema, "Q", %{"address" => "Q-1"})

      assert Locations.lookup_by_address(schema, "x' OR '1'='1") == {:error, :not_found}
    end
  end

  describe "criterion 7: tenant isolation (INV-1, INV-5, INV-10)" do
    test "another tenant's address is the same answer as an unknown one", %{schema: a} do
      %{schema: b} = installed_tenant!("gh3810-addr-b")
      mk!(b, "ONLY", %{"address" => "B-ONLY-1"})
      shared_a = mk!(a, "SA", %{"address" => "SHARED-1"})
      shared_b = mk!(b, "SB", %{"address" => "SHARED-1"})
      before_b = rows(b)

      foreign = Locations.lookup_by_address(a, "B-ONLY-1")
      assert foreign == {:error, :not_found}
      assert foreign == Locations.lookup_by_address(a, "NOWHERE-1")

      assert {:ok, %{"record_id" => id_a}} = Locations.lookup_by_address(a, "SHARED-1")
      assert {:ok, %{"record_id" => id_b}} = Locations.lookup_by_address(b, "SHARED-1")
      assert id_a == shared_a["record_id"]
      assert id_b == shared_b["record_id"]
      assert rows(b) == before_b
    end
  end

  describe "criterion 8: query shape" do
    test "Ecto query, pinned address, :prefix option, no SQL text" do
      [_, body] = @source |> File.read!() |> String.split("def lookup_by_address(", parts: 2)
      [body, _] = String.split(body, "@doc", parts: 2)

      assert body =~ "from("
      assert body =~ "== ^address"
      assert body =~ "prefix: prefix"
      refute body =~ "Repo.query"
      refute body =~ "\#{"
    end
  end
end

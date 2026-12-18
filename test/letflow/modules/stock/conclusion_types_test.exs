Code.require_file("stock_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.ConclusionTypesTest do
  @moduledoc """
  T-4598 / BP-STOCK-01 slice S1 (design `docs/bp/stock/conclusions.md` section 4): the two
  conclusion record types of the stock pack, `stock_conclusion` (header) and
  `stock_conclusion_item` (one catalog item under a conclusion).

  The proof the slice asks for, in three parts:

  * T-1: an installed tenant HAS the two types -- an active definition, a table, managed by the
    stock module and declared `:tenant_wide` (a conclusion belongs to the company, not to an org
    unit, decision 0051 M4), with the fields of the design section 4 and no scope column;
  * T-2: the generic record write routes REFUSE a write on them (`entity_type_managed`): the
    module owns them, only the module's own writer may write;
  * T-3: a conclusion of one tenant is NOT readable from another one (INV-1).

  The upgrade leg of the slice (an installed tenant gets the types BY MODULE UPGRADE) is played
  in `test/letflow/modules/stock/pack_bump_upgrade_test.exs`, which upgrades a tenant installed
  with the released pack through the real upgrade route.

  `async: false`: tenant provisioning switches the sandbox to `:auto` and the install runs DDL.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Entities.Definitions
  alias Letflow.Entities.EntityDefinition
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Modules.ReadApi
  alias Letflow.Modules.Stock
  alias Letflow.Repo
  alias Letflow.StockFixture, as: S
  alias Letflow.TenantProvisioning

  @types ~w(stock_conclusion stock_conclusion_item)

  @moduletag timeout: 240_000

  setup do
    ctx = S.setup_oidc!([:a, :b])
    a = S.tenant!("stk-cn", ctx.names.a)
    b = S.tenant!("stk-cnb", ctx.names.b)

    %{
      a: a,
      b: b,
      schema: a.schema_name,
      schema_b: b.schema_name,
      tok_a: S.token(ctx, :a, ["TENANT_ADMIN"])
    }
  end

  defp conclusion_attrs do
    %{
      entity_type: "stock_conclusion",
      field_values: %{
        "number" => "TH-0001",
        "conclusion_date" => "2026-12-01",
        "name" => "TH-0001 от 01.12.2026",
        "kind" => "import",
        "tnved_code" => "8471300000",
        "valid_from" => "2026-12-01",
        "valid_to" => "2027-12-01",
        "state" => "draft"
      },
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }
  end

  test "T-1 the install brings the two types: active definition, table, managed, tenant-wide",
       ctx do
    for name <- @types do
      assert {:ok, %EntityDefinition{status: :active}} =
               Definitions.get_active_definition_by_name(name, ctx.schema)

      assert {:ok, table} = TenantProvisioning.table_name_for_entity_type(name)
      assert TenantProvisioning.entity_table_exists?(ctx.schema, table)
    end

    manifest = Stock.manifest()
    assert Enum.filter(manifest.manages_entity_types, &(&1 in @types)) == @types
    assert manifest.scope_declarations["stock_conclusion"] == :tenant_wide
    assert manifest.scope_declarations["stock_conclusion_item"] == :tenant_wide

    # the fields of the design section 4
    {:ok, definition} = Definitions.get_active_definition_by_name("stock_conclusion", ctx.schema)
    fields = definition.definition_json["fields"]
    names = Enum.map(fields, & &1["name"])

    for field <- [
          "number",
          "conclusion_date",
          "name",
          "kind",
          "tnved_code",
          "valid_from",
          "valid_to",
          "state",
          "issued_by",
          "note",
          "cancelled_at",
          "cancel_reason"
        ] do
      assert field in names, "#{field} is missing from the conclusion record"
    end

    # no scope column: the type is tenant-wide (decision 0051 M4)
    refute "org_unit_id" in names

    # the line carries the header reference and the item
    {:ok, item_definition} =
      Definitions.get_active_definition_by_name("stock_conclusion_item", ctx.schema)

    item_names = Enum.map(item_definition.definition_json["fields"], & &1["name"])
    assert "conclusion_id" in item_names
    assert "catalog_item_id" in item_names
    refute "org_unit_id" in item_names
  end

  test "T-2 the generic record write is refused on the two types: the module owns them", ctx do
    for name <- @types do
      assert {:error, :entity_type_managed} =
               Records.create_record(
                 %{entity_type: name, field_values: %{"number" => "x"}},
                 ctx.schema,
                 :tenant
               )
    end

    # the same refusal through the generic HTTP route
    conn =
      Plug.Test.conn(
        :post,
        "/api/v1/entities/records/stock_conclusion",
        Jason.encode!(%{"field_values" => %{"number" => "TH-0001"}})
      )
      |> Plug.Conn.put_req_header("authorization", "Bearer " <> ctx.tok_a)
      |> Plug.Conn.put_req_header("content-type", "application/json")
      |> Plug.Conn.put_req_header("x-tenant-slug", ctx.a.tenant.slug)
      |> Letflow.Router.call(Letflow.Router.init([]))

    assert conn.status == 403, conn.resp_body
    assert %{"code" => "entity_type_managed", "status" => 403} = Jason.decode!(conn.resp_body)

    # nothing was written
    assert Repo.get_by(Latest, [entity_type: "stock_conclusion"], prefix: ctx.schema) == nil
  end

  test "T-3 a conclusion of one tenant is not readable from another one", ctx do
    owner = ManagedTypes.owner_for!(Stock)

    assert {:ok, created} = Records.create_record(conclusion_attrs(), ctx.schema, owner)
    record_id = created.record.record_id

    # the owner of the module may write it; the record is in the tenant's own schema
    assert Repo.get_by(Latest, [record_id: record_id, entity_type: "stock_conclusion"],
             prefix: ctx.schema
           )

    assert {:ok, _record} = ReadApi.lookup(ctx.schema, record_id, ["stock_conclusion"])

    # the other tenant has the same type installed and still does not see the record
    assert {:ok, %EntityDefinition{status: :active}} =
             Definitions.get_active_definition_by_name("stock_conclusion", ctx.schema_b)

    assert Repo.get_by(Latest, [record_id: record_id, entity_type: "stock_conclusion"],
             prefix: ctx.schema_b
           ) == nil

    assert {:error, :not_found} = ReadApi.lookup(ctx.schema_b, record_id, ["stock_conclusion"])
  end
end

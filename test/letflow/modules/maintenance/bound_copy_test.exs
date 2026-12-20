Code.require_file("../stock/stock_fixture.exs", __DIR__)
Code.require_file("../assets/assets_fixture.exs", __DIR__)

defmodule Letflow.Modules.Maintenance.BoundCopyTest do
  @moduledoc """
  T-4872 (B6): a tenant with a bound copy of `maintenance_work_order` starts its orders from the copy
  (by id) and the copy's `maintenance_work` task completes; a running instance of the standard keeps
  its row after the bind; another tenant runs the module's own row; a bound copy that is no longer
  active is refused with 409 `definition_not_active`, never a silent fall back. Committed tenants,
  Sandbox `:auto`, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.AssetsFixture, as: A
  alias Letflow.Definitions.{Bindings, ProcessDefinition}
  alias Letflow.Engine.Task
  alias Letflow.Entities.Record.Latest
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Modules.Installs
  alias Letflow.StockFixture, as: S

  @base "/api/v1/modules/maintenance"
  @modules ["org", "catalog_items", "locations", "codes", "stock", "assets", "maintenance"]
  @key "maintenance_work_order"

  setup do
    ctx = S.setup_oidc!([:a, :b])
    a = tenant!("mnt-bc-a", ctx.names.a)
    b = tenant!("mnt-bc-b", ctx.names.b)
    tok_a = S.token(ctx, :a, ["TENANT_ADMIN"], sub: "mnt-bc-admin-a")
    tok_b = S.token(ctx, :b, ["TENANT_ADMIN"], sub: "mnt-bc-admin-b")

    {:ok,
     Map.merge(ctx, %{
       a: a,
       b: b,
       tok_a: tok_a,
       tok_b: tok_b,
       unit_a: unit!(tok_a),
       unit_b: unit!(tok_b)
     })}
  end

  defp tenant!(prefix, realm) do
    t = S.tenant!(prefix, realm, install: false)
    {:ok, _} = Letflow.Entities.EventTypes.seed!(t.schema_name)
    on_exit(fn -> S.drop_pack_rows!(t.tenant_id) end)

    for m <- @modules do
      {:ok, _} =
        Installs.install(m, Ecto.UUID.generate(),
          prefix: t.schema_name,
          rationale: "test: T-4872"
        )
    end

    t
  end

  defp req(method, path, token, body) do
    conn =
      case body do
        nil -> Plug.Test.conn(method, path)
        body -> Plug.Test.conn(method, path, Jason.encode!(body))
      end

    conn
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
    |> Plug.Conn.put_req_header("content-type", "application/json")
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp key, do: Ecto.UUID.generate()

  defp org!(tok, path, body) do
    conn = req(:post, "/api/v1/modules/org" <> path, tok, Map.put(body, "idempotency_key", key()))
    assert conn.status == 201, conn.resp_body
    Jason.decode!(conn.resp_body)
  end

  defp unit!(tok) do
    n = System.unique_integer([:positive])

    le =
      org!(tok, "/legal-entities", %{
        "code" => "L#{n}",
        "name" => "L#{n}",
        "bin" => String.pad_leading("#{n}", 12, "1")
      })["record_id"]

    site =
      org!(tok, "/sites", %{"code" => "S#{n}", "name" => "S#{n}", "legal_entity_id" => le})[
        "record_id"
      ]

    org!(tok, "/units", %{
      "code" => "U#{n}",
      "name" => "U#{n}",
      "legal_entity_id" => le,
      "site_id" => site
    })["record_id"]
  end

  defp card!(schema, unit) do
    n = "M-#{System.unique_integer([:positive])}"
    A.card!(schema, n, %{"org_unit_id" => unit, "name" => "Pump #{n}"}).record_id
  end

  defp order(tok, schema, unit) do
    body = %{
      "asset_card_id" => card!(schema, unit),
      "description" => "Replace the seal",
      "urgency" => "normal",
      "idempotency_key" => key()
    }

    req(:post, @base <> "/orders", tok, body)
  end

  defp order!(tok, schema, unit) do
    conn = order(tok, schema, unit)
    assert conn.status == 201, conn.resp_body
    Jason.decode!(conn.resp_body)
  end

  defp instance_row(schema, order_id) do
    iid =
      Repo.one!(from(l in Latest, where: l.record_id == ^order_id, select: l.field_values),
        prefix: schema
      )["instance_id"]

    Repo.one!(from(p in InstanceProjection, where: p.instance_id == ^iid), prefix: schema)
  end

  defp standard!(schema),
    do:
      Repo.one!(
        from(d in ProcessDefinition,
          where: d.name == ^@key and d.status == :active and d.owner_module == "maintenance"
        ),
        prefix: schema
      )

  defp bind_copy!(schema) do
    # the standard is active once the first order was made
    standard = standard!(schema)
    # a person activator holds its roles in the tenant (the run-time module-call check reads them)
    admin = Letflow.Support.TokenMintFixture.role_holder!(schema, ["TENANT_ADMIN"])

    copy =
      %ProcessDefinition{}
      |> Ecto.Changeset.change(%{
        name: "my-work-order-#{System.unique_integer([:positive])}",
        version: "1",
        status: :active,
        graph: standard.graph,
        created_by: standard.created_by
      })
      |> Repo.insert!(prefix: schema)

    activator = %{
      user_id: admin.id,
      roles: ["TENANT_ADMIN"],
      entities_records_write?: true,
      permissions: ["DefinitionsActivate", "EntitiesRecordsWrite", "MaintenanceOrderManage"],
      # the signed document records the permission of each module function the graph calls
      catalogue_permissions: ["MaintenanceOrderManage"]
    }

    {:ok, activated_by} =
      Letflow.Definitions.entity_writes_activated_by(copy, activator, DateTime.utc_now(), schema)

    copy =
      copy |> Ecto.Changeset.change(%{activated_by: activated_by}) |> Repo.update!(prefix: schema)

    {:ok, _row} =
      Bindings.bind(
        schema,
        @key,
        %{"definition_id" => copy.id, "based_on_version" => 1, "reason" => "our own flow"},
        %{user_id: Ecto.UUID.generate(), trace_id: nil}
      )

    copy
  end

  test "MB-1 a bound copy starts the order and its work task completes", ctx do
    running = order!(ctx.tok_a, ctx.a.schema_name, ctx.unit_a)
    standard = standard!(ctx.a.schema_name)
    assert instance_row(ctx.a.schema_name, running["id"]).definition_id == standard.id

    copy = bind_copy!(ctx.a.schema_name)
    bound = order!(ctx.tok_a, ctx.a.schema_name, ctx.unit_a)
    row = instance_row(ctx.a.schema_name, bound["id"])
    assert row.definition_id == copy.id

    work =
      Repo.one!(
        from(t in Task,
          where: t.instance_id == ^row.instance_id and t.node_id == "maintenance_work"
        ),
        prefix: ctx.a.schema_name
      )

    done =
      req(:post, "/api/v1/tasks/#{work.id}/complete", ctx.tok_a, %{"work_done" => "Seal replaced"})

    assert done.status == 200, done.resp_body

    # the running standard instance keeps its row, also after an unbind
    {:ok, _} = Bindings.unbind(ctx.a.schema_name, @key, %{user_id: Ecto.UUID.generate()})
    assert instance_row(ctx.a.schema_name, running["id"]).definition_id == standard.id
    assert instance_row(ctx.a.schema_name, bound["id"]).definition_id == copy.id
  end

  test "MB-2 another tenant without a row runs the module's own row", ctx do
    _ = order!(ctx.tok_a, ctx.a.schema_name, ctx.unit_a)
    _copy = bind_copy!(ctx.a.schema_name)

    other = order!(ctx.tok_b, ctx.b.schema_name, ctx.unit_b)

    assert instance_row(ctx.b.schema_name, other["id"]).definition_id ==
             standard!(ctx.b.schema_name).id
  end

  test "MB-3 a bound copy that is not active is refused, never a fall back", ctx do
    _ = order!(ctx.tok_a, ctx.a.schema_name, ctx.unit_a)
    copy = bind_copy!(ctx.a.schema_name)
    copy |> Ecto.Changeset.change(%{status: :archived}) |> Repo.update!(prefix: ctx.a.schema_name)

    conn = order(ctx.tok_a, ctx.a.schema_name, ctx.unit_a)
    assert conn.status == 409, conn.resp_body
    assert conn.resp_body =~ "definition_not_active", conn.resp_body
  end
end

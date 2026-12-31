Code.require_file("kind_change_fixture.exs", __DIR__)
Code.require_file("../stock/stock_fixture.exs", __DIR__)
Code.require_file("../stock/documents_fixture.exs", __DIR__)

defmodule Letflow.Modules.Assets.KindChangeReversalTest do
  @moduledoc """
  GH #3901 / REQ-760 part B (assets C15): the pair reversal of a posted change of kind through the
  REAL HTTP path: `POST /documents/:id/reverse` starts `assets_kind_change_reversal`, completing its
  one task reverses BOTH entries in one transaction, writes both reversed marks and retires the
  cards. Committed tenants, Sandbox `:auto`, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.AssetsDocsFixture, as: D
  alias Letflow.CatalogItemsFixture, as: Cat
  alias Letflow.Engine
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Identity
  alias Letflow.Identity.User
  alias Letflow.KindChangeFixture, as: K
  alias Letflow.Repo
  alias Letflow.StockDocsFixture, as: SD
  alias Letflow.StockFixture, as: SF
  alias Letflow.Support.RoleScopeGrantsFixture, as: RSG
  alias Letflow.Support.TokenMintFixture

  @moduletag timeout: 300_000

  setup do
    ctx = D.setup!([:a, :b])
    ctx = Map.merge(ctx, D.tenant_b!(ctx))
    {:ok, Map.merge(ctx, %{ka: K.masters!(ctx.schema), kb: K.masters!(ctx.b.schema_name)})}
  end

  # -- helpers ------------------------------------------------------------------------------------

  defp receive_stock!(schema, token, m, qty) do
    supplier = Cat.counterparty!(schema, "SUP#{System.unique_integer([:positive])}")

    body = %{
      "kind" => "receipt",
      "org_unit_id" => m.unit,
      "location_id" => m.location,
      "responsible_id" => m.employee,
      "event_time" => DateTime.to_iso8601(DateTime.utc_now()),
      "counterparty_id" => supplier.record_id,
      "lines" => [%{"catalog_item_id" => m.item, "catalog_uom_id" => m.uom, "quantity" => qty}]
    }

    doc = SD.request(:post, "/documents", token, body) |> D.status!(201)
    SD.request(:post, "/documents/#{doc["id"]}/issue", token) |> D.status!(200)

    conn = D.claim_and_complete(D.pending_task(%{schema: schema}, doc["id"], "post"), token)
    assert conn.status == 200, conn.resp_body
  end

  # A posted change of kind of 20 low value and 1 fixed, from 25 received.
  defp posted!(ctx) do
    m = ctx.ka
    receive_stock!(ctx.schema, ctx.tok_a, m, "25")

    lines = [
      K.line(m, %{"quantity" => "20", "target_kind" => "low_value"}),
      K.line(m, %{"quantity" => "1", "target_kind" => "fixed", "asset_name" => "Server"})
    ]

    id = D.issue!(ctx, K.body(m, %{}, lines))["id"]
    D.run_task!(ctx, id)
  end

  defp reverse(ctx, id, body \\ %{"reason_code" => "wrong_document"}, token \\ nil),
    do: D.request(:post, "/documents/#{id}/reverse", token || ctx.tok_a, body)

  defp reason(conn, status), do: conn |> D.status!(status) |> Map.fetch!("reason")

  defp stock_total(m, token) do
    (SF.get("/balances?sku=#{m.item}", token) |> D.status!(200))["rows"]
    |> Enum.reduce(Decimal.new(0), &Decimal.add(Decimal.new(&1["quantity"]), &2))
  end

  defp card(ctx, card_id) do
    Repo.one!(
      from(r in Letflow.Entities.Record.Latest,
        where: r.entity_type == "assets_card" and r.record_id == ^card_id and not r.deleted
      ),
      prefix: ctx.schema
    ).field_values
  end

  # Ledger entries by cause, marks of BOTH modules by mark, and the active flag of the cards.
  defp snapshot(ctx, posted) do
    id = posted["id"]

    %{rows: entries} =
      Repo.query!(
        ~s|SELECT ledger_id, cause, count(*) FROM "#{ctx.schema}".ledger_entry WHERE document_id = $1 GROUP BY 1, 2|,
        [id]
      )

    %{rows: marks} =
      Repo.query!(
        ~s|SELECT entity_type, field_values->>'mark', count(*) FROM "#{ctx.schema}".entity_record_latest WHERE entity_type IN ('assets_posting_mark', 'stock_posting_mark') AND NOT deleted AND field_values->>'document_id' = $1 GROUP BY 1, 2|,
        [id]
      )

    actives = Enum.map(posted["lines"], &card(ctx, &1["asset_card_id"])["active"])
    {Enum.sort(entries), Enum.sort(marks), actives}
  end

  defp complete_as(ctx, task, user) do
    Engine.complete_task(
      task.id,
      %{output_variables: %{}, actor_id: user.id, idempotency_key: Ecto.UUID.generate()},
      prefix: ctx.schema,
      credential: :oidc
    )
  end

  defp admin(ctx), do: TokenMintFixture.role_holder!(ctx.schema, ["TENANT_ADMIN"])

  # -- the pair reversal ---------------------------------------------------------------------------

  test "V1 reverse reverses both entries, writes both marks and retires the cards", ctx do
    m = ctx.ka
    posted = posted!(ctx)
    id = posted["id"]

    assert reverse(ctx, id) |> D.status!(200) |> Map.fetch!("state") == "posted"
    assert reason(reverse(ctx, id), 409) == "reversal_pending"

    reversed = D.run_task!(ctx, id, "reverse")
    assert reversed["state"] == "reversed" and reversed["posting_check"] == "ok"
    assert is_binary(reversed["reversed_at"]) and is_binary(reversed["reversed_by"])
    assert reversed["entry_id"] == posted["entry_id"]

    assert snapshot(ctx, posted) ==
             {[
                ["assets", "kind_change_in", 1],
                ["assets", "reversal", 1],
                ["stock", "kind_change_out", 1],
                ["stock", "reversal", 1]
              ],
              [
                ["assets_posting_mark", "posted", 1],
                ["assets_posting_mark", "reversed", 1],
                ["stock_posting_mark", "posted", 1],
                ["stock_posting_mark", "reversed", 1]
              ], [false, false]}

    # balances are back to the values before the posting
    assert Decimal.equal?(stock_total(m, ctx.tok_a), Decimal.new(25))
    for line <- posted["lines"], do: assert(D.balances(ctx, line["asset_card_id"]) == [])

    # the answers of a reversed document, and its cancel
    assert reason(reverse(ctx, id), 409) == "document_reversed"

    assert reason(D.request(:post, "/documents/#{id}/post", ctx.tok_a), 409) ==
             "document_posted"

    too_long = %{"reason" => String.duplicate("x", 2001)}

    assert reason(D.request(:post, "/documents/#{id}/cancel", ctx.tok_a, too_long), 422) ==
             "reason_too_long"

    cancelled = D.request(:post, "/documents/#{id}/cancel", ctx.tok_a, %{}) |> D.status!(200)
    assert cancelled["state"] == "cancelled"
  end

  test "V2 refusals before a reversal: not posted, reason, and the retry of a lost start", ctx do
    m = ctx.ka
    draft = D.save!(ctx, K.body(m))
    assert reason(reverse(ctx, draft["id"]), 409) == "document_not_posted"

    Application.put_env(:letflow, :assets_post_start_fail?, true)
    lost = D.issue!(ctx, K.body(m))
    Application.delete_env(:letflow, :assets_post_start_fail?)
    assert D.pending_task(ctx, lost["id"], "post") == nil

    D.request(:post, "/documents/#{lost["id"]}/post", ctx.tok_a) |> D.status!(200)
    assert D.pending_task(ctx, lost["id"], "post")

    assert reason(D.request(:post, "/documents/#{lost["id"]}/cancel", ctx.tok_a, %{}), 409) ==
             "posting_pending"

    posted = posted!(ctx)

    assert reason(reverse(ctx, posted["id"], %{"reason_code" => "other"}), 422) ==
             "reason_required"

    assert reason(D.request(:post, "/documents/#{posted["id"]}/cancel", ctx.tok_a, %{}), 409) ==
             "document_posted"

    assert D.pending_task(ctx, posted["id"], "reverse") == nil
  end

  test "V3 after the fixed card moved to another responsible the reversal changes nothing", ctx do
    m = ctx.ka
    posted = posted!(ctx)
    fixed = Enum.find(posted["lines"], &(&1["target_kind"] == "fixed"))

    change = %{
      "kind" => "change",
      "org_unit_id" => m.unit,
      "location_id" => m.location,
      "from_material_responsible_id" => m.employee2,
      "to_material_responsible_id" => m.employee,
      "event_time" => DateTime.to_iso8601(DateTime.utc_now()),
      "lines" => [%{"asset_id" => fixed["asset_card_id"], "quantity" => "1"}]
    }

    D.run_task!(ctx, D.issue!(ctx, change)["id"])
    before = snapshot(ctx, posted)

    reverse(ctx, posted["id"]) |> D.status!(200)
    task = D.pending_task(ctx, posted["id"], "reverse")

    assert {:error, refusal} = complete_as(ctx, task, admin(ctx))
    assert inspect(refusal) =~ "insufficient"
    assert snapshot(ctx, posted) == before
    assert Decimal.equal?(stock_total(m, ctx.tok_a), Decimal.new(4))
    assert D.get!(ctx, posted["id"])["state"] == "posted"
  end

  test "V4 a core reversal of only one of the two entries is refused posting_is_paired", ctx do
    # activates the plain `assets_reversal`
    other = D.commission!(ctx)
    reverse(ctx, other["id"]) |> D.status!(200)

    posted = posted!(ctx)
    before = snapshot(ctx, posted)
    reverse(ctx, posted["id"]) |> D.status!(200)
    pair = D.pending_task(ctx, posted["id"], "reverse")

    vars = Repo.get!(InstanceProjection, pair.instance_id, prefix: ctx.schema).variables
    single = update_in(vars, ["posting"], &Map.delete(&1, "retire_cards"))

    {:ok, %{instance_id: instance_id}} =
      Engine.create(
        %{
          definition_name: "assets_reversal",
          initial_variables: Map.delete(single, "stock_posting"),
          actor_id: Ecto.UUID.generate(),
          idempotency_key: Ecto.UUID.generate()
        },
        prefix: ctx.schema,
        module_start: true
      )

    task = Repo.get_by!(Letflow.Engine.Task, [instance_id: instance_id], prefix: ctx.schema)

    assert {:error, refusal} = complete_as(ctx, task, admin(ctx))
    assert inspect(refusal) =~ "posting_is_paired"
    assert snapshot(ctx, posted) == before
  end

  # -- tenancy and authority -----------------------------------------------------------------------

  defp money_routes(id),
    do: [
      {:post, "/documents/#{id}/reverse", %{"reason_code" => "wrong_document"}},
      {:post, "/documents/#{id}/cancel", %{}},
      {:post, "/documents/#{id}/post", nil}
    ]

  test "T1 API token and a scoped grant get 404, a task worker 403, tenant B 404", ctx do
    posted = posted!(ctx)
    id = posted["id"]
    before = snapshot(ctx, posted)

    user = admin(ctx)

    {:ok, %{plaintext: plaintext}} =
      Identity.create_token(user.id, %{roles: ["TENANT_ADMIN"], expires_at: nil},
        prefix: ctx.schema
      )

    slug = Repo.get!(Letflow.Identity.Tenant, ctx.a.tenant_id).slug

    for {method, path, body} <- money_routes(id) do
      conn =
        Plug.Test.conn(method, "/api/v1/modules/assets" <> path, body && Jason.encode!(body))
        |> Plug.Conn.put_req_header("authorization", "Bearer " <> plaintext)
        |> Plug.Conn.put_req_header("content-type", "application/json")
        |> Plug.Conn.put_req_header("x-tenant-slug", slug)
        |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

      assert conn.status == 404, "api token #{path}: #{conn.status}"
    end

    worker = Letflow.AssetsRegisterFixture.token(ctx, :a, ["TASK_WORKER"], sub: "worker-kc")

    for {method, path, body} <- money_routes(id) do
      assert D.request(method, path, worker, body).status == 403, "worker #{path}"
      assert D.request(method, path, ctx.tok_b, body).status == 404, "tenant b #{path}"
    end

    assert snapshot(ctx, posted) == before
    assert D.pending_task(ctx, id, "reverse") == nil

    assert (SF.get("/movements?document_id=#{id}", ctx.tok_b) |> D.status!(200))["rows"] == []
    assert Decimal.equal?(stock_total(ctx.kb, ctx.tok_b), Decimal.new(0))

    # a TENANT_ADMIN grant that is scoped to a node, not tenant-wide
    scoped = Letflow.AssetsRegisterFixture.token(ctx, :a, ["TENANT_ADMIN"], sub: "scoped-kc")
    D.request(:get, "/documents", scoped)
    holder = Repo.one!(from(u in User, where: u.username == "scoped-kc"), prefix: ctx.schema)

    _ =
      RSG.raw_delete_rows!(
        ctx.schema,
        RSG.group_of!(ctx.schema, "TENANT_ADMIN"),
        "TENANT_ADMIN"
      )

    :ok = RSG.raw_user_row!(ctx.schema, holder.id, "TENANT_ADMIN", RSG.node!(ctx.schema))

    for {method, path, body} <- money_routes(id) do
      assert D.request(method, path, scoped, body).status == 404, "scoped #{path}"
    end

    assert snapshot(ctx, posted) == before
  end
end

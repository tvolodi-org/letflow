Code.require_file("procurement_fixture.exs", __DIR__)

defmodule Letflow.Modules.Procurement.RequestListTest do
  @moduledoc """
  T-3839: `GET /purchase-requests` and `RequestList.list/4` (D-251). Visibility (own vs all), the
  tenant prefix as the only data path, cursor paging with a cap, and 422 on a bad cursor, limit or
  status. Every TENANT_ADMIN also holds Decide, so the requester-only branch is tested at the
  context level and the decider branch over HTTP.
  """

  use Letflow.DataCase, async: false

  import Plug.Conn
  import Plug.Test

  alias Letflow.Modules.Procurement.PurchaseRequests
  alias Letflow.Modules.Procurement.RequestList
  alias Letflow.ProcurementFixture, as: Fixture
  alias Letflow.ModuleConnCase, as: M

  @base "/api/v1/modules/procurement/purchase-requests"

  setup do
    a = Fixture.tenant!("t3839a")
    b = Fixture.tenant!("t3839b")
    admin = Fixture.user!(a, ["TENANT_ADMIN"])
    other = Fixture.user!(a, ["TENANT_ADMIN"])
    worker = Fixture.user!(a, ["TASK_WORKER"])
    admin_b = Fixture.user!(b, ["TENANT_ADMIN"])
    %{a: a, b: b, admin: admin, other: other, worker: worker, admin_b: admin_b}
  end

  defp get(path, user) do
    conn(:get, path)
    |> put_req_header("authorization", "Bearer " <> user.plaintext)
    |> put_req_header("x-tenant-slug", user.slug)
    |> put_req_header("x-trace-id", "t-3839")
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp draft!(ctx, user) do
    {:ok, %{document_id: id}} =
      PurchaseRequests.create(ctx.a.schema, user.user_id, Fixture.params(ctx.a))

    id
  end

  test "a decider sees every request of the tenant, with the row shape", ctx do
    mine = draft!(ctx, ctx.admin)
    theirs = draft!(ctx, ctx.other)
    submitted = Fixture.issued!(ctx.a, ctx.admin.user_id)

    conn = get(@base, ctx.admin)
    assert conn.status == 200
    %{"items" => items, "next_cursor" => nil} = M.json(conn)
    ids = Enum.map(items, & &1["document_id"])
    assert Enum.sort(ids) == Enum.sort([mine, theirs, submitted.id])

    row = Enum.find(items, &(&1["document_id"] == mine))
    assert row["status"] == "draft"
    assert row["requester"] == ctx.admin.user_id
    assert row["line_count"] == 1
    assert row["version_no"] == 1
    assert is_integer(row["number"]) or is_nil(row["number"])
    assert is_binary(row["updated_at"])
    assert Enum.find(items, &(&1["document_id"] == submitted.id))["status"] == "submitted"
  end

  test "a requester without Decide sees only own requests", ctx do
    mine = draft!(ctx, ctx.worker)
    _theirs = draft!(ctx, ctx.admin)

    assert {:ok, %{items: [row]}} = RequestList.list(ctx.a.schema, ctx.worker.user_id, false, %{})
    assert row.document_id == mine

    assert {:ok, %{items: items}} = RequestList.list(ctx.a.schema, ctx.worker.user_id, true, %{})
    assert length(items) == 2
  end

  test "a role without Read is refused", ctx do
    assert get(@base, ctx.worker).status == 403
  end

  test "another tenant never sees these requests (INV-10, INV-1)", ctx do
    _ = draft!(ctx, ctx.admin)
    conn = get(@base, ctx.admin_b)
    assert conn.status == 200
    assert %{"items" => []} = M.json(conn)
  end

  test "status filter keeps only that state", ctx do
    _draft = draft!(ctx, ctx.admin)
    submitted = Fixture.issued!(ctx.a, ctx.admin.user_id)

    %{"items" => [row]} = M.json(get(@base <> "?status=submitted", ctx.admin))
    assert row["document_id"] == submitted.id
    %{"items" => []} = M.json(get(@base <> "?status=approved", ctx.admin))
  end

  test "cursor paging visits every row once", ctx do
    ids = for _ <- 1..3, do: draft!(ctx, ctx.admin)

    %{"items" => p1, "next_cursor" => c1} = M.json(get(@base <> "?limit=2", ctx.admin))
    assert length(p1) == 2 and is_binary(c1)

    %{"items" => p2, "next_cursor" => nil} =
      M.json(get(@base <> "?limit=2&cursor=" <> c1, ctx.admin))

    assert length(p2) == 1

    assert Enum.sort(Enum.map(p1 ++ p2, & &1["document_id"])) == Enum.sort(ids)
  end

  test "a bad cursor, status or limit is 422; the page size is capped", ctx do
    for q <- [
          "cursor=%%%",
          "cursor=" <> Base.url_encode64("x|y", padding: false),
          "status=bogus",
          "limit=0",
          "limit=101",
          "limit=abc"
        ] do
      assert get(@base <> "?" <> q, ctx.admin).status == 422, q
    end

    assert RequestList.max_limit() == 100
  end
end

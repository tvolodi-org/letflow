Code.require_file("../stock/count_freeze_fixture.exs", __DIR__)
Code.require_file("batch_fixture.exs", __DIR__)
Code.require_file("../procurement/procurement_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.QcDecideRoutesTest do
  @moduledoc """
  REQ-931 part 2 (MES M6): `POST /samples/:sample_id/decide` of `Letflow.Modules.MesCore.Router`
  through the full pipeline with real (sign-in) tokens and two companies. The decision writes the
  sample and the lot of the batch in one transaction (`Qc.decide_lot/5`).
  """

  use Letflow.DataCase, async: false

  import Plug.Conn
  import Plug.Test
  import Letflow.ModuleConnCase, only: [json: 1]

  alias Letflow.CatalogItemsFixture, as: Cat
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.MesBatchFixture
  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Installs
  alias Letflow.Modules.MesCore
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P

  @moduletag timeout: 300_000
  @base "/api/v1/modules/mes_core"

  defp company!(x, m) do
    {:ok, _} =
      Installs.install("mes_core", Ecto.UUID.generate(), prefix: x.schema, rationale: "REQ-931")

    product = Cat.item!(x.schema, Fx.unique("P"), m.uom, %{"tracking_policy" => "lot"}).record_id
    Map.merge(x, %{m: m, product: product})
  end

  setup do
    ctx = P.setup!([:a, :b])
    other = P.tenant_b!(ctx)
    a = company!(ctx, ctx.ma)

    b =
      company!(
        Map.merge(ctx, %{schema: other.b.schema_name, tok_a: other.tok_b}),
        other.mb
      )

    Map.merge(%{a: a, b: b}, %{
      keeper: S.token(ctx, :a, ["STOREKEEPER"], sub: "keeper-5074"),
      auditor: S.token(ctx, :a, ["TENANT_AUDITOR"], sub: "auditor-5074"),
      worker: S.token(ctx, :a, ["TASK_WORKER"], sub: "worker-5074"),
      analyst: S.token(ctx, :a, ["MES_QC_ANALYST"], sub: "analyst-5141"),
      releaser: S.token(ctx, :a, ["MES_QA_RELEASER"], sub: "releaser-5141"),
      tenant: ctx.a
    })
  end

  defp call(method, path, token, body \\ nil, key \\ :auto) do
    base =
      case body do
        nil ->
          conn(method, @base <> path)

        b ->
          conn(method, @base <> path, Jason.encode!(b))
          |> put_req_header("content-type", "application/json")
      end

    base
    |> put_req_header("authorization", "Bearer " <> token)
    |> idem(method, key)
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp idem(conn, :post, :auto), do: put_req_header(conn, "idempotency-key", Ecto.UUID.generate())

  defp idem(conn, :post, key) when is_binary(key),
    do: put_req_header(conn, "idempotency-key", key)

  defp idem(conn, _method, _key), do: conn

  defp opts, do: %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}

  # A batch (lot code L1) with its lot born in `status`, and one open sample with one line.
  defp setup_batch!(c, status \\ "quarantine", lines \\ :in) do
    product =
      Cat.item!(c.schema, Fx.unique("P"), c.m.uom, %{"tracking_policy" => "lot"}).record_id

    r = MesBatchFixture.records!(c.schema, c.m, product)

    {:ok, lot} =
      CatalogItems.create_lot(
        c.schema,
        %{"item_id" => product, "code" => "L1", "quality_status" => status},
        opts()
      )

    s = json(call(:post, "/batches/#{r.batch}/samples", c.tok_a, %{}))

    value = if lines == :out, do: "9", else: "7"
    body = %{"parameter" => "ph", "value" => value, "limit_min" => "6", "limit_max" => "8"}

    if lines != :none,
      do: assert(call(:post, results_path(s["record_id"]), c.tok_a, body).status == 201)

    %{batch: r.batch, sample: s["record_id"], lot: lot["record_id"]}
  end

  defp results_path(sample), do: "/samples/#{sample}/results"
  defp decide_path(sample), do: "/samples/#{sample}/decide"

  defp decide(c, sample, body, user \\ nil, key \\ :auto),
    do: call(:post, decide_path(sample), user || c.tok_a, body, key)

  defp sample_status(c, sample),
    do: json(call(:get, "/samples/#{sample}", c.tok_a))["status"]

  defp lot_status(c, lot) do
    {:ok, l} = Letflow.Modules.ReadApi.lookup(c.schema, lot, ["catalog_lot"])
    Map.get(l, "quality_status", "released")
  end

  defp refused(conn, status, reason) do
    assert conn.status == status, "#{conn.status} #{conn.resp_body}"
    assert json(conn)["reason"] == reason, conn.resp_body
  end

  defp audits(schema, action) do
    %{rows: rows} =
      Letflow.Repo.query!(
        ~s|SELECT before_state, after_state FROM "#{schema}".audit_entries WHERE action = $1|,
        [action]
      )

    rows
  end

  test "AC4 release needs a line and all in limits: 409 no_results, 409 results_out_of_limits; hold and reject need a note: 422; final: 409 sample_decided; unknown decision 422",
       %{a: a} do
    none = setup_batch!(a, "quarantine", :none)
    refused(decide(a, none.sample, %{"decision" => "release"}), 409, "no_results")

    out = setup_batch!(a, "quarantine", :out)
    refused(decide(a, out.sample, %{"decision" => "release"}), 409, "results_out_of_limits")

    for d <- ["hold", "reject"] do
      conn = decide(a, none.sample, %{"decision" => d})
      refused(conn, 422, "note_invalid")
      assert json(conn)["field"] == "note"
    end

    for bad <- ["approve", 7, nil] do
      conn = decide(a, none.sample, %{"decision" => bad})
      assert conn.status == 422, conn.resp_body
    end

    conn = decide(a, none.sample, %{"decision" => "approve"})
    refused(conn, 422, "decision_invalid")
    assert json(conn)["field"] == "decision"

    assert {sample_status(a, none.sample), lot_status(a, none.lot)} == {"open", "quarantine"}

    ok = setup_batch!(a)
    assert decide(a, ok.sample, %{"decision" => "release"}).status == 200
    refused(decide(a, ok.sample, %{"decision" => "reject", "note" => "x"}), 409, "sample_decided")
  end

  test "REQ-936: MES_QC_ANALYST is refused the decision (403, sample open); MES_QA_RELEASER makes it",
       %{a: a, analyst: analyst, releaser: releaser} do
    s = setup_batch!(a)
    body = %{"decision" => "release"}

    assert decide(a, s.sample, body, analyst).status == 403
    assert {sample_status(a, s.sample), lot_status(a, s.lot)} == {"open", "quarantine"}

    conn = decide(a, s.sample, body, releaser)
    assert conn.status == 200, conn.resp_body
    assert {sample_status(a, s.sample), lot_status(a, s.lot)} == {"released", "released"}
  end

  test "AC4 MesQcManage without CatalogLotQuality: 403, sample open, lot unchanged",
       %{a: a, tenant: tenant} do
    s = setup_batch!(a)
    {:ok, uid} = Ecto.UUID.cast(Ecto.UUID.generate())
    row = %{principal_type: :user, tenant_wide: true, scope_node_id: nil}

    # MES_QC_ANALYST holds MesQcManage without CatalogLotQuality (mes_role_matrix_test.exs); here the
    # refusal is also driven through the one guard the handler calls (`ModuleGuard.check/2`, overlay-aware):
    # the same TENANT_ADMIN principal passes with an interactive sign-in and is refused as a token.
    send_decide = fn credential ->
      grants =
        if credential == :oidc,
          do: %Letflow.Api.Scope.Grants{user_id: uid, rows_by_role: %{"TENANT_ADMIN" => [row]}},
          else: :token

      ctx = %{
        credential: credential,
        user_id: uid,
        tenant_id: tenant.tenant_id,
        roles: ["TENANT_ADMIN"],
        scope_grants: grants
      }

      conn(:post, "/samples/#{s.sample}/decide", Jason.encode!(%{"decision" => "release"}))
      |> put_req_header("content-type", "application/json")
      |> put_req_header("idempotency-key", Ecto.UUID.generate())
      |> assign(:auth_context, ctx)
      |> assign(:scoped_opts, prefix: a.schema)
      |> assign(:role_overlay, %{})
      |> MesCore.Router.call(MesCore.Router.init([]))
    end

    conn = send_decide.(:api_token)
    assert conn.status == 403, "#{conn.status} #{conn.resp_body}"
    assert {sample_status(a, s.sample), lot_status(a, s.lot)} == {"open", "quarantine"}
    assert audits(a.schema, "catalog_lot.quality_changed") == []

    # an interactive sign-in passes the guard (the answer is not the 403 of the guard)
    refute send_decide.(:oidc).status == 403
  end

  test "AC5 table: release/hold/reject set released/quarantine/rejected; a refused move: 409, sample unchanged (open) and lot unchanged; a no-op same status writes no lot audit",
       %{a: a} do
    for {d, note, lot_after} <- [
          {"release", nil, "released"},
          {"hold", "check again", "quarantine"},
          {"reject", "bad", "rejected"}
        ] do
      s = setup_batch!(a)
      body = if note, do: %{"decision" => d, "note" => note}, else: %{"decision" => d}
      conn = decide(a, s.sample, body)
      assert conn.status == 200, conn.resp_body
      assert lot_status(a, s.lot) == lot_after

      assert json(conn)["status"] ==
               %{"release" => "released", "hold" => "held", "reject" => "rejected"}[d]
    end

    # a released lot cannot go straight to rejected: the sample stays open
    s = setup_batch!(a, "released")

    refused(
      decide(a, s.sample, %{"decision" => "reject", "note" => "late"}),
      409,
      "transition_not_allowed"
    )

    assert {sample_status(a, s.sample), lot_status(a, s.lot)} == {"open", "released"}

    # hold on a lot already in quarantine: the sample is held, the lot is untouched, no lot audit for it
    q = setup_batch!(a)
    before = length(audits(a.schema, "catalog_lot.quality_changed"))
    assert decide(a, q.sample, %{"decision" => "hold", "note" => "n"}).status == 200
    assert {sample_status(a, q.sample), lot_status(a, q.lot)} == {"held", "quarantine"}
    assert length(audits(a.schema, "catalog_lot.quality_changed")) == before
  end

  test "AC5 batch with no lot: 404, nothing written; the lot write is in the same transaction", %{
    a: a
  } do
    r = MesBatchFixture.records!(a.schema, a.m, a.product)
    s = json(call(:post, "/batches/#{r.batch}/samples", a.tok_a, %{}))

    body = %{"parameter" => "ph", "value" => "7"}
    assert call(:post, results_path(s["record_id"]), a.tok_a, body).status == 201

    assert decide(a, s["record_id"], %{"decision" => "release"}).status == 404
    assert sample_status(a, s["record_id"]) == "open"
    assert audits(a.schema, "mes_qc_sample.release") == []
  end

  test "AC6 audit entries mes_qc_sample.release and catalog_lot.quality_changed with before/after",
       %{a: a} do
    s = setup_batch!(a)
    assert decide(a, s.sample, %{"decision" => "release"}).status == 200
    assert [_] = audits(a.schema, "mes_qc_sample.release")
    assert [[old, new]] = audits(a.schema, "catalog_lot.quality_changed")
    assert old["quality_status"] == "quarantine" and new["quality_status"] == "released"
  end

  test "AC8 replay of one key writes no second lot status; AC10a crafted quality_status, decided_by in body: 422",
       %{a: a} do
    s = setup_batch!(a)
    key = Ecto.UUID.generate()
    assert decide(a, s.sample, %{"decision" => "release"}, nil, key).status == 200

    assert decide(a, s.sample, %{"decision" => "release"}, nil, key).status == 409

    assert length(audits(a.schema, "catalog_lot.quality_changed")) == 1

    c = setup_batch!(a)

    for {k, v} <- [
          {"quality_status", "released"},
          {"decided_by", Ecto.UUID.generate()},
          {"status", "released"}
        ] do
      refused(decide(a, c.sample, %{"decision" => "release", k => v}), 422, "field_not_allowed")
    end

    assert {sample_status(a, c.sample), lot_status(a, c.lot)} == {"open", "quarantine"}
  end

  test "AC10b cross-company 404, no lot of A changes; AC10c matrix, 401",
       %{a: a, b: b, keeper: keeper, auditor: auditor, worker: worker} do
    s = setup_batch!(a)
    assert decide(a, s.sample, %{"decision" => "release"}, b.tok_a).status == 404

    for user <- [keeper, auditor, worker] do
      assert decide(a, s.sample, %{"decision" => "release"}, user).status == 403
    end

    anon =
      conn(:post, @base <> decide_path(s.sample), "{}")
      |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))

    assert anon.status == 401
    assert {sample_status(a, s.sample), lot_status(a, s.lot)} == {"open", "quarantine"}
    assert decide(a, Ecto.UUID.generate(), %{"decision" => "release"}).status == 404
    assert decide(a, "not-a-uuid", %{"decision" => "release"}).status == 404
  end
end

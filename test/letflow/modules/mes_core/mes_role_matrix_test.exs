Code.require_file("../stock/count_freeze_fixture.exs", __DIR__)
Code.require_file("batch_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.MesRoleMatrixTest do
  @moduledoc """
  REQ-936 part 5 (BP-MES-21, D-290): the four MES roles hold their `mes_core` permissions.
  Covers lib/letflow/modules/mes_core/mes_core.ex (`role_grants`): the role x permission table
  (criteria 2, 3, 5) and the matrix per route through the full pipeline with sign-in tokens (criteria
  7, 8). Committed tenants, Sandbox `:auto`, `async: false`.
  """

  use Letflow.DataCase, async: false

  import Letflow.MesBatchFixture, only: [records!: 3]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.Authorization
  alias Letflow.CatalogItemsFixture, as: Cat
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.Installs
  alias Letflow.Modules.MesCore
  alias Letflow.ProcurementFixture, as: Users
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P

  Code.require_file("../procurement/procurement_fixture.exs", __DIR__)

  @moduletag timeout: 600_000
  @base "/api/v1/modules/mes_core"
  @admins [:TENANT_ADMIN, :PLATFORM_ADMIN]

  # REQ-936 criterion 2, the mes_core half, written once as data. Every pair not listed is refused.
  @matrix %{
    MES_OPERATOR: [
      :MesRecipeRead,
      :MesWorkOrderRead,
      :MesWorkOrderManage,
      :MesBatchPost,
      :MesDeviationRead,
      :MesDeviationManage
    ],
    MES_SHIFT_LEAD: [
      :MesRecipeRead,
      :MesRecipeManage,
      :MesWorkOrderRead,
      :MesWorkOrderManage,
      :MesQcRead,
      :MesTraceRead,
      :MesBatchReportRead,
      :MesDeviationRead,
      :MesDeviationManage,
      :MesCertificateRead
    ],
    MES_QC_ANALYST: [
      :MesQcRead,
      :MesQcManage,
      :MesBatchReportRead,
      :MesDeviationRead,
      :MesTraceRead
    ],
    MES_QA_RELEASER: [
      :MesQcRead,
      :MesQcManage,
      :MesWorkOrderRead,
      :MesTraceRead,
      :MesBatchReportRead,
      :MesDeviationRead,
      :MesDeviationManage,
      :MesCertificateRead
    ]
  }
  @mes Map.keys(@matrix)

  defp allowed?(role, permission),
    do: role in @admins or permission in Map.get(@matrix, role, [])

  # -- the manifest ----------------------------------------------------------------------------

  test "AC2 the matrix: each of the four roles x each of the twelve permissions" do
    permissions = MesCore.manifest().permissions
    assert length(permissions) == 12

    for role <- @mes, permission <- permissions do
      assert Authorization.role_allows?(role, permission) == permission in @matrix[role],
             inspect({role, permission})
    end
  end

  test "AC3 role_grants: known roles, mes_core permissions only, no other module grants one" do
    m = MesCore.manifest()

    assert Map.new(m.role_grants, fn {r, ps} -> {r, Enum.sort(ps)} end) ==
             Map.new(@matrix, fn {r, ps} -> {r, Enum.sort(ps)} end)

    for {role, permissions} <- m.role_grants do
      assert role in Authorization.roles()
      assert permissions -- m.permissions == [], inspect(role)
    end

    for mod <- Catalog.entry_modules(), mod != MesCore, {_, ps} <- mod.manifest().role_grants do
      assert Enum.filter(ps, &(&1 in m.permissions)) == [], inspect(mod)
    end

    pairs = for {r, ps} <- m.role_grants, p <- ps, do: {r, p}
    # M10 signed its pairs at 0.18.0, M11 (REQ-937) the two certificate pairs at 0.19.0.
    signed = for {r, p, _v, "D-290"} <- m.grants_widening, do: {r, p}
    assert Enum.sort(signed) == Enum.sort(pairs)
    assert Catalog.validate(m) == :ok
  end

  test "AC5 the administrators hold all twelve; the golden allows exactly the matrix and the two admins" do
    permissions = MesCore.manifest().permissions

    for role <- @admins, permission <- permissions do
      assert Authorization.role_allows?(role, permission), inspect({role, permission})
    end

    rows =
      "priv/permission_matrix/modules/mes_core.golden"
      |> File.read!()
      |> String.split("\n", trim: true)
      |> Enum.reject(&String.starts_with?(&1, "#"))
      |> Enum.map(&String.split(&1, " "))

    assert length(rows) == length(Authorization.roles()) * length(permissions)

    for [role, permission, allowed | _] <- rows do
      pair = {String.to_existing_atom(role), String.to_existing_atom(permission)}
      assert allowed == to_string(allowed?(elem(pair, 0), elem(pair, 1))), inspect(pair)
    end
  end

  # -- the routes -------------------------------------------------------------------------------

  defp stock!(x, m) do
    line = %{
      "catalog_item_id" => m.lot_item,
      "catalog_uom_id" => m.uom,
      "catalog_lot_id" => m.lot,
      "quantity" => "10"
    }

    doc = P.issue!(x, D.body(m, nil, %{"lines" => [line]}))
    P.post_and_complete!(x, doc["id"])
  end

  defp company! do
    ctx = P.setup!([:a])

    {:ok, _} =
      Installs.install("mes_core", Ecto.UUID.generate(), prefix: ctx.schema, rationale: "REQ-936")

    stock!(ctx, ctx.ma)

    product =
      Cat.item!(ctx.schema, Fx.unique("P"), ctx.ma.uom, %{"tracking_policy" => "lot"}).record_id

    records = records!(ctx.schema, ctx.ma, product)
    Map.merge(ctx, %{m: ctx.ma, order: records.order, batch: records.batch})
  end

  defp token(c, roles, sub), do: S.token(c, :a, roles, sub: "mx-" <> sub)

  defp call(method, path, token, body \\ nil, headers \\ []) do
    conn =
      case body do
        nil ->
          conn(method, @base <> path)

        b ->
          conn(method, @base <> path, Jason.encode!(b))
          |> put_req_header("content-type", "application/json")
      end

    conn = put_req_header(conn, "authorization", "Bearer " <> token)

    conn =
      if method == :post,
        do: put_req_header(conn, "idempotency-key", Ecto.UUID.generate()),
        else: conn

    headers
    |> Enum.reduce(conn, fn {k, v}, acc -> put_req_header(acc, k, v) end)
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  # Unknown ids and an empty body: an allowed caller gets past the policy (404 / 422), writes nothing.
  defp probe(method, path, token) do
    path = String.replace(path, ~r/:[a-z_]+/, Ecto.UUID.generate())
    verb = method |> String.downcase() |> String.to_existing_atom()
    call(verb, path, token, if(verb == :post, do: %{}))
  end

  # What a route asks for beyond its policy key, through a tenant realm's sign-in:
  # - a PLATFORM_ADMIN claim of a tenant realm carries no authority (INV-10), so every route refuses it
  #   (the permission itself is held, see AC5);
  # - decide also checks CatalogLotQuality in its handler (REQ-931): releaser and TENANT_ADMIN only;
  # - the batch movements are stock ledger rows, so the read needs StockRead too (REQ-929): the operator,
  #   who holds StockPost but not StockRead (REQ-936 criterion 2), is refused.
  defp route_allowed?(:PLATFORM_ADMIN, _method, _path, _permission), do: false

  defp route_allowed?(role, "POST", "/samples/:sample_id/decide", permission),
    do: allowed?(role, permission) and role in [:MES_QA_RELEASER, :TENANT_ADMIN]

  defp route_allowed?(:MES_OPERATOR, "GET", "/work-orders/:id/batch-movements", _), do: false
  defp route_allowed?(role, _method, _path, permission), do: allowed?(role, permission)

  test "AC8 per route: every route x each of the thirteen roles; a caller with no role is refused" do
    c = company!()
    routes = MesCore.manifest().route_policies
    roles = Authorization.roles()
    assert length(roles) == 13

    tokens = Map.new(roles, &{&1, token(c, [to_string(&1)], to_string(&1))})
    none = token(c, [], "none")

    wrong =
      for {method, path, permission} <- routes,
          role <- roles,
          conn = probe(method, path, tokens[role]),
          expected = route_allowed?(role, method, path, permission),
          conn.status == 401 or conn.status != 403 != expected,
          do: {role, method, path, expected, conn.status, conn.resp_body}

    assert wrong == []

    for {method, path, _} <- routes do
      assert probe(method, path, none).status == 403, "#{method} #{path}"
    end
  end

  test "AC8 trace: MesTraceRead without the stock read is the uniform 404; the MES readers get 200" do
    c = company!()

    for role <- ~w(MES_SHIFT_LEAD MES_QC_ANALYST MES_QA_RELEASER), dir <- ~w(backward forward) do
      conn = call(:get, "/trace/#{dir}/#{c.m.lot}", token(c, [role], role))
      assert conn.status == 200, "#{role} #{dir}: #{conn.status} #{conn.resp_body}"
    end

    # Every MES role with MesTraceRead also holds StockRead, so the caller without the ledger read is an
    # API token of such a role: the route policy passes, the ledger authorization refuses.
    api = Users.user!(%{schema: c.schema, slug: c.a.tenant.slug}, ["MES_SHIFT_LEAD"])
    slug = [{"x-tenant-slug", c.a.tenant.slug}]
    refused = call(:get, "/trace/backward/#{c.m.lot}", api.plaintext, nil, slug)
    unknown = call(:get, "/trace/backward/#{Ecto.UUID.generate()}", api.plaintext, nil, slug)
    assert {refused.status, unknown.status} == {404, 404}

    assert Map.delete(Jason.decode!(refused.resp_body), "trace_id") ==
             Map.delete(Jason.decode!(unknown.resp_body), "trace_id")

    operator = call(:get, "/trace/backward/#{c.m.lot}", token(c, ["MES_OPERATOR"], "op"))
    assert operator.status == 403
  end

  test "AC8 the operator posts a batch; the analyst is refused the decision the releaser makes" do
    c = company!()
    operator = token(c, ["MES_OPERATOR"], "op")
    analyst = token(c, ["MES_QC_ANALYST"], "qc")
    releaser = token(c, ["MES_QA_RELEASER"], "qa")

    consume = %{
      "lines" => [
        %{
          "lot_id" => c.m.lot,
          "location_id" => c.m.location,
          "quantity" => "4",
          "responsible_id" => c.m.employee
        }
      ]
    }

    lead = token(c, ["MES_SHIFT_LEAD"], "lead")
    assert call(:post, "/work-orders/#{c.order}/consume", lead, consume).status == 403
    posted = call(:post, "/work-orders/#{c.order}/consume", operator, consume)
    assert posted.status == 200, posted.resp_body

    # "L1" is the lot code of the fixture's batch record.
    produced =
      call(:post, "/work-orders/#{c.order}/produce", operator, %{
        "lot_code" => "L1",
        "location_id" => c.m.location,
        "quantity" => "8",
        "responsible_id" => c.m.employee
      })

    assert produced.status == 200, produced.resp_body

    drawn = call(:post, "/batches/#{c.batch}/samples", analyst, %{})
    assert drawn.status == 201, drawn.resp_body
    sample = Jason.decode!(drawn.resp_body)["record_id"]

    line = %{"parameter" => "ph", "value" => "7", "limit_min" => "6", "limit_max" => "8"}
    assert call(:post, "/samples/#{sample}/results", analyst, line).status == 201

    release = %{"decision" => "release"}
    assert call(:post, "/samples/#{sample}/decide", analyst, release).status == 403
    decided = call(:post, "/samples/#{sample}/decide", releaser, release)
    assert decided.status == 200, decided.resp_body
  end
end

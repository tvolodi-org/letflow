Code.require_file("../stock/posting_fixture.exs", __DIR__)

defmodule Letflow.Modules.MesCore.RoleSeedsTest do
  @moduledoc """
  REQ-967 criteria 2, 4, 5 (MES M10b part 2, BP-MES-21): `Letflow.Modules.MesCore.ensure_seeds/2`
  (lib/letflow/modules/mes_core/mes_core.ex) binds the four plant roles at install and through
  `POST /api/v1/tenant/modules/mes_core/ensure-seeds`, the tenant administrator reads them through
  `GET /api/v1/identity/roles`, and nothing else moves. A tenant that installed the module before
  the roles existed is played by removing the four bindings. `async: false`: the install runs DDL.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Audit.Entry
  alias Letflow.Identity.Group
  alias Letflow.Identity.GroupMember
  alias Letflow.Identity.TenantRole
  alias Letflow.Identity.User
  alias Letflow.Modules.Installs
  alias Letflow.Modules.MesCore
  alias Letflow.Modules.TenantModule
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P

  @moduletag timeout: 300_000
  @plant ~w(MES_OPERATOR MES_QA_RELEASER MES_QC_ANALYST MES_SHIFT_LEAD)
  @path "/api/v1/tenant/modules/mes_core/ensure-seeds"

  setup do
    ctx = P.setup!([:a, :b])
    Map.put(ctx, :actor, Ecto.UUID.generate())
  end

  defp api(token, method, path, body \\ nil) do
    conn =
      if body do
        Plug.Test.conn(method, path, Jason.encode!(body))
        |> Plug.Conn.put_req_header("content-type", "application/json")
      else
        Plug.Test.conn(method, path)
      end

    conn
    |> Plug.Conn.put_req_header("authorization", "Bearer " <> token)
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp install!(schema, actor) do
    assert {:ok, _} = Installs.install("mes_core", actor, prefix: schema, rationale: "REQ-967")
  end

  # The state of a tenant that never had the four bindings.
  defp unbind!(schema) do
    Repo.delete_all(from(t in TenantRole, where: t.name in @plant), prefix: schema)
  end

  defp bindings(schema) do
    Repo.all(
      from(t in TenantRole,
        join: g in Group,
        on: g.id == t.group_id,
        where: t.name in @plant,
        order_by: t.name,
        select: {t.name, t.kind, g.name}
      ),
      prefix: schema
    )
  end

  defp expected, do: Enum.map(@plant, &{&1, :platform_role, &1})

  defp snapshot(schema) do
    %{
      roles:
        Repo.all(from(t in TenantRole, order_by: t.name, select: {t.name, t.kind, t.group_id}),
          prefix: schema
        ),
      groups:
        Repo.all(from(g in Group, order_by: g.name, select: {g.name, g.id}), prefix: schema),
      members:
        Repo.all(
          from(m in GroupMember,
            order_by: [m.group_id, m.user_id],
            select: {m.group_id, m.user_id}
          ),
          prefix: schema
        ),
      markers:
        Repo.all(from(u in User, order_by: u.id, select: {u.id, u.role_claims_synced_at}),
          prefix: schema
        ),
      audit: Repo.aggregate(Entry, :count, prefix: schema)
    }
  end

  defp resets(schema),
    do: Repo.all(from(e in Entry, where: e.action == "role_claims_sync.reset"), prefix: schema)

  defp module_version(schema),
    do: Repo.get_by!(TenantModule, [module_id: "mes_core"], prefix: schema).version

  test "install binds the four plant roles to their groups and resets the sync markers", ctx do
    unbind!(ctx.schema)

    Repo.update_all(User, [set: [role_claims_synced_at: DateTime.utc_now()]], prefix: ctx.schema)

    install!(ctx.schema, ctx.actor)

    assert bindings(ctx.schema) == expected()
    assert Enum.all?(snapshot(ctx.schema).markers, fn {_id, at} -> is_nil(at) end)
    assert [reset] = resets(ctx.schema)
    assert reset.actor_id == ctx.actor
  end

  test "ensure-seeds repairs an older install, shows in GET /identity/roles, then is a no-op",
       ctx do
    install!(ctx.schema, ctx.actor)
    unbind!(ctx.schema)
    version = module_version(ctx.schema)
    manifest = MesCore.manifest()

    conn = api(ctx.tok_a, :post, @path, %{})
    assert conn.status == 200, conn.resp_body
    assert bindings(ctx.schema) == expected()
    assert module_version(ctx.schema) == version
    assert MesCore.manifest() == manifest

    listed = api(ctx.tok_a, :get, "/api/v1/identity/roles")
    assert listed.status == 200, listed.resp_body

    groups = Map.new(snapshot(ctx.schema).groups)
    items = Enum.filter(S.json(listed)["items"], &(&1["name"] in @plant))
    assert Enum.sort(Enum.map(items, & &1["name"])) == @plant

    for item <- items do
      assert item["kind"] == "platform_role"
      assert item["group_id"] == groups[item["name"]]
    end

    before = snapshot(ctx.schema)
    again = api(ctx.tok_a, :post, @path, %{})
    assert again.status == 200, again.resp_body
    after_second = snapshot(ctx.schema)
    assert Map.drop(after_second, [:audit, :markers]) == Map.drop(before, [:audit, :markers])
    assert resets(ctx.schema) |> length() == 1
    assert :ok = MesCore.ensure_seeds(ctx.schema, %{actor_id: ctx.actor})
    assert Map.drop(snapshot(ctx.schema), [:markers]) == Map.drop(after_second, [:markers])
  end

  test "a tenant without mes_core is refused like any module not installed, nothing written",
       ctx do
    unbind!(ctx.schema)
    # The first request of a token reads its claims once; do it before the snapshot.
    assert api(ctx.tok_a, :get, "/api/v1/identity/roles").status == 200
    before = snapshot(ctx.schema)

    conn = api(ctx.tok_a, :post, @path, %{})
    assert conn.status == 404, conn.resp_body
    assert bindings(ctx.schema) == []

    assert Map.drop(snapshot(ctx.schema), [:markers, :audit]) ==
             Map.drop(before, [:markers, :audit])

    assert resets(ctx.schema) == []
  end

  test "a caller without ModulesManage is refused 403 and writes nothing", ctx do
    install!(ctx.schema, ctx.actor)
    unbind!(ctx.schema)
    keeper = S.token(ctx, :a, ["STOREKEEPER"], sub: "keeper-967")
    resets_before = resets(ctx.schema)

    conn = api(keeper, :post, @path, %{})
    assert conn.status == 403, conn.resp_body
    assert bindings(ctx.schema) == []
    assert resets(ctx.schema) == resets_before
  end

  test "the backfill of one tenant leaves every other tenant as it was", ctx do
    other = P.tenant_b!(ctx)
    b = other.b.schema_name
    install!(ctx.schema, ctx.actor)
    unbind!(ctx.schema)
    unbind!(b)
    before = snapshot(b)

    conn = api(ctx.tok_a, :post, @path, %{})
    assert conn.status == 200, conn.resp_body

    assert bindings(ctx.schema) == expected()
    assert snapshot(b) == before
  end

  test "a routing role that holds a plant role's name fails closed and installs nothing", ctx do
    unbind!(ctx.schema)

    {:ok, group} =
      Letflow.Identity.RoleRegistry.get_or_create_group_by_name("MES_OPERATOR",
        prefix: ctx.schema
      )

    Repo.insert!(
      %TenantRole{name: "MES_OPERATOR", kind: :process_routing_role, group_id: group.id},
      prefix: ctx.schema
    )

    assert {:error, {:on_install_failed, {:role_name_taken_by_routing_role, "MES_OPERATOR"}}} =
             Installs.install("mes_core", ctx.actor, prefix: ctx.schema, rationale: "REQ-967")

    assert bindings(ctx.schema) == [{"MES_OPERATOR", :process_routing_role, "MES_OPERATOR"}]
    refute Repo.get_by(TenantModule, [module_id: "mes_core"], prefix: ctx.schema)
  end
end

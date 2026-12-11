defmodule Letflow.Routers.TenantsListFilterSortTest do
  @moduledoc """
  SR-12: `GET /tenants` takes `status`, `sort` and `direction`, answers `applied`,
  and refuses an unknown value with a 422 (never a silent ignore).
  """

  use Letflow.DataCase, async: false

  import Plug.Test
  import Plug.Conn

  import Ecto.Query, only: [from: 2]

  alias Letflow.Identity.Tenant
  alias Letflow.Support.PlatformTenantFixture
  alias Letflow.TenantFixture

  @opts Letflow.Routers.Tenants.init([])

  setup do
    caller = TenantFixture.provisioned_tenant!(slug_prefix: "sr12-caller")
    a = TenantFixture.provisioned_tenant!(slug_prefix: "sr12-aaa")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "sr12-bbb")
    c = TenantFixture.provisioned_tenant!(slug_prefix: "sr12-ccc")

    set(a, display_name: "Zeta sr12", status: :inactive, idp_realm_id: "realm-b", days: 3)
    set(b, display_name: "Alpha sr12", status: :active, idp_realm_id: "realm-c", days: 2)
    set(c, display_name: "Mid sr12", status: :active, idp_realm_id: "realm-a", days: 1)

    %{caller: caller, slugs: Enum.map([a, b, c], & &1.tenant.slug)}
  end

  defp set(fixture, opts) do
    {days, opts} = Keyword.pop!(opts, :days)
    at = NaiveDateTime.add(~N[2030-01-10 00:00:00], days * 86_400)

    Repo.update_all(from(t in Tenant, where: t.id == ^fixture.tenant_id),
      set: [inserted_at: at] ++ opts
    )
  end

  defp get(caller, qs, roles \\ ["PLATFORM_ADMIN"]) do
    if "PLATFORM_ADMIN" in roles, do: PlatformTenantFixture.pin!(caller.tenant_id)

    conn(:get, "/?" <> qs)
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: caller.tenant_id,
      roles: roles
    })
    |> assign(:trace_id, "t")
    |> Letflow.Routers.Tenants.call(@opts)
  end

  defp ours(resp, slugs) do
    for %{"slug" => s} <- Jason.decode!(resp.resp_body)["items"], s in slugs, do: s
  end

  test "status filter, each value, case-insensitive", %{caller: caller, slugs: [a, b, c]} do
    r = get(caller, "status=inactive&search=sr12")
    assert r.status == 200
    assert ours(r, [a, b, c]) == [a]
    assert Jason.decode!(r.resp_body)["applied"]["status"] == "inactive"

    r = get(caller, "status=ACTIVE&search=sr12")
    assert Enum.sort(ours(r, [a, b, c])) == Enum.sort([b, c])
  end

  test "each column in both directions", %{caller: caller, slugs: [a, b, c]} do
    expected = %{
      "display_name" => [b, c, a],
      "slug" => [a, b, c],
      "idp_realm" => [c, a, b],
      "created" => [c, b, a]
    }

    for {col, asc} <- expected, {dir, want} <- [{"asc", asc}, {"desc", Enum.reverse(asc)}] do
      r = get(caller, "search=sr12&sort=#{col}&direction=#{dir}")
      assert r.status == 200, col
      assert ours(r, [a, b, c]) == want, "#{col} #{dir}"
      applied = Jason.decode!(r.resp_body)["applied"]
      assert applied["sort"] == col and applied["direction"] == dir
    end
  end

  test "status column sorts active before inactive and back", %{caller: caller, slugs: [a, b, c]} do
    asc = get(caller, "search=sr12&sort=status&direction=asc") |> ours([a, b, c])
    assert List.first(asc) in [b, c] and List.last(asc) == a
    desc = get(caller, "search=sr12&sort=status&direction=desc") |> ours([a, b, c])
    assert List.first(desc) == a
  end

  test "sorted pages follow the cursor without overlap", %{caller: caller, slugs: [a, b, c]} do
    r1 = get(caller, "search=sr12&sort=slug&page_size=2")
    body = Jason.decode!(r1.resp_body)
    assert length(body["items"]) == 2 and is_binary(body["next_cursor"])
    r2 = get(caller, "search=sr12&sort=slug&page_size=2&cursor=#{body["next_cursor"]}")
    assert r2.status == 200, r2.resp_body
    assert ours(r1, [a, b, c]) ++ ours(r2, [a, b, c]) == [a, b, c]
  end

  test "default order and applied are unchanged without parameters", %{
    caller: caller,
    slugs: [a, b, c]
  } do
    r = get(caller, "search=sr12")
    assert ours(r, [a, b, c]) == [c, b, a]

    assert Jason.decode!(r.resp_body)["applied"] == %{
             "status" => nil,
             "sort" => nil,
             "direction" => nil
           }
  end

  test "unknown values are 422, not ignored", %{caller: caller} do
    for qs <- ["status=bogus", "sort=bogus", "sort=slug&direction=up", "direction=desc"] do
      r = get(caller, qs)
      assert r.status == 422, qs
    end
  end

  test "caller without platform-admin still gets the canonical 403", %{caller: caller} do
    for qs <- ["status=active", "sort=slug", "status=bogus"] do
      r = get(caller, qs, ["PROCESS_DESIGNER"])
      assert r.status == 403
      assert Jason.decode!(r.resp_body)["detail"] == "insufficient permissions"
    end
  end
end

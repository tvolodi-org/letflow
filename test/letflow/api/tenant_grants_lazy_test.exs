defmodule Letflow.Api.TenantGrantsLazyTest do
  @moduledoc """
  T-4613: the per-role grant overlay of a request is read lazily -- no `tenant_modules` query until
  a decision asks about a permission the caller could hold through a grant, one query per store,
  none when an earlier step of the request already loaded the row, and fail closed.

  `async: false`: tenant provisioning switches the sandbox to `:auto`.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Api.Authorization
  alias Letflow.Api.TenantGrants
  alias Letflow.Modules.TenantModule
  alias Letflow.TenantFixture

  setup do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4613")

    row!(t.schema_name, "assets", %{"storekeeper_grants" => ["AssetsRead"]})

    row!(t.schema_name, "hr", %{
      "role_grants" => %{"STOREKEEPER" => ["HrAccess"], "TASK_WORKER" => ["HrAccess"]}
    })

    {:ok, prefix: t.schema_name}
  end

  defp row!(prefix, module_id, settings) do
    Repo.insert!(
      %TenantModule{
        module_id: module_id,
        version: "1.0.0",
        installed_at: DateTime.utc_now(),
        settings: settings
      },
      prefix: prefix
    )
  end

  defp queries(fun) do
    me = self()
    ref = make_ref()
    id = "t4613-#{System.unique_integer([:positive])}"

    :telemetry.attach(
      id,
      [:letflow, :repo, :query],
      fn _e, _m, meta, _c -> if self() == me, do: send(me, {ref, meta.source}) end,
      nil
    )

    result = fun.()
    :telemetry.detach(id)
    {result, drain(ref, [])}
  end

  defp drain(ref, acc) do
    receive do
      {^ref, source} -> drain(ref, [source | acc])
    after
      0 -> Enum.reverse(acc)
    end
  end

  test "building the reader and asking about a non-grantable or baseline permission reads nothing",
       %{prefix: prefix} do
    assert {false, []} =
             queries(fn ->
               overlay = TenantGrants.lazy_for([:TASK_WORKER], prefix)
               Authorization.role_allows?(:TASK_WORKER, :UsersGroupsRolesManage, overlay)
             end)

    assert {true, []} =
             queries(fn ->
               overlay = TenantGrants.lazy_for([:TENANT_ADMIN], prefix)
               Authorization.role_allows?(:TENANT_ADMIN, :DataExport, overlay)
             end)
  end

  test "a grantable question reads its store once; a second question issues 0 queries",
       %{prefix: prefix} do
    overlay = TenantGrants.lazy_for([:TASK_WORKER], prefix)

    assert {true, ["tenant_modules"]} =
             queries(fn -> Authorization.role_allows?(:TASK_WORKER, :HrAccess, overlay) end)

    assert {false, []} =
             queries(fn ->
               Authorization.role_allows?(:TASK_WORKER, :HrOrdersSignRead, overlay)
             end)
  end

  test "the memo belongs to one reader: the next request reads again", %{prefix: prefix} do
    for _request <- 1..2 do
      overlay = TenantGrants.lazy_for([:TASK_WORKER], prefix)

      assert {true, ["tenant_modules"]} =
               queries(fn -> Authorization.role_allows?(:TASK_WORKER, :HrAccess, overlay) end)
    end
  end

  test "a row an earlier step of the request loaded is reused", %{prefix: prefix} do
    preloaded = %{"hr" => %{"role_grants" => %{"TASK_WORKER" => ["HrAccess"]}}}
    overlay = TenantGrants.lazy_for([:TASK_WORKER], prefix, preloaded)

    assert {true, []} =
             queries(fn -> Authorization.role_allows?(:TASK_WORKER, :HrAccess, overlay) end)

    no_row = TenantGrants.lazy_for([:TASK_WORKER], prefix, %{"hr" => nil})

    assert {false, []} =
             queries(fn -> Authorization.role_allows?(:TASK_WORKER, :HrAccess, no_row) end)
  end

  test "an unreadable store is no grant (fail closed)" do
    overlay = TenantGrants.lazy_for([:TASK_WORKER], "tenant_" <> String.duplicate("0", 32))
    refute Authorization.role_allows?(:TASK_WORKER, :HrAccess, overlay)
  end

  test "a role granted by both stores keeps both grants", %{prefix: prefix} do
    lazy = TenantGrants.lazy_for([:STOREKEEPER], prefix)

    for overlay <- [TenantGrants.resolve(lazy), TenantGrants.load(prefix)] do
      assert Enum.sort(Map.fetch!(overlay, :STOREKEEPER)) == [:AssetsRead, :HrAccess]
    end
  end
end

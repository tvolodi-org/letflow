defmodule Letflow.Approval.RoutesTest do
  @moduledoc """
  T-4219 (BP-PLATFORM-39 part A): `Letflow.Approval.Routes` and its table. IDs C-1..C-10 of the design:
  C-1 empty list, C-2 role stage, C-3 person stage, C-4 refusal order, C-5 holders, C-6 equal PUT,
  C-7 clear, C-8 uninstalled module, C-9 counting rule, C-10 tenant isolation, M-1 table.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Approval.Route
  alias Letflow.Approval.Routes
  alias Letflow.Audit.Entry
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo
  alias Letflow.SodSupport, as: S
  alias Letflow.TenantFixture

  defp tenant! do
    t = S.tenant!()
    install!(t.schema_name, "stock")
    t
  end

  defp install!(schema, module_id, status \\ :active) do
    Repo.insert!(
      %TenantModule{
        module_id: module_id,
        version: "1.0.0",
        installed_at: DateTime.utc_now(),
        status: status
      },
      prefix: schema
    )
  end

  defp actor, do: %{user_id: Ecto.UUID.generate(), trace_id: nil}
  defp rows(t), do: Repo.all(Route, prefix: t.schema_name)

  defp audits(t),
    do:
      Repo.all(from(a in Entry, where: a.action == "approval_route.changed"),
        prefix: t.schema_name
      )

  defp body(who, n, extra \\ %{}),
    do: %{
      "stages" => [Map.merge(%{"who" => who, "how_many" => n}, extra)],
      "reason" => "UAT"
    }

  defp role!(t, name, holders) do
    users = for i <- 1..holders, do: S.insert_user!(t.schema_name, "h#{i}")
    S.grant_role!(t.schema_name, name, Enum.map(users, & &1.id))
    users
  end

  test "M-1 the table exists, empty, and is in the expected table list" do
    t = tenant!()
    assert rows(t) == []
    assert "approval_routes" in TenantFixture.expected_tenant_tables()
  end

  test "C-1 no row: every installed module with no stages; nothing written" do
    t = tenant!()

    assert [%{module_id: "stock", installed: true, stages: [], changed_at: nil}] =
             Routes.list(t.schema_name)

    assert rows(t) == []
  end

  test "C-2 a role stage with N holders is saved with one audit entry" do
    t = tenant!()
    role!(t, "approvers", 2)
    a = actor()

    assert {:ok, item} =
             Routes.put_route(t.schema_name, "stock", body(%{"role" => "approvers"}, 2), a)

    assert [%{"how_many" => 2, "one_action" => false}] = item.stages
    assert [row] = rows(t)
    assert row.module_id == "stock" and row.changed_by == a.user_id
    assert [entry] = audits(t)
    assert entry.before_state["stages"] == []
    assert [%{"how_many" => 2}] = entry.after_state["stages"]
  end

  test "C-3 a person stage: active user ok with one_action; how_many 2 refused" do
    t = tenant!()
    u = S.insert_user!(t.schema_name, "p")
    who = %{"user_id" => u.id}

    assert {:ok, %{stages: [%{"one_action" => true}]}} =
             Routes.put_route(
               t.schema_name,
               "stock",
               body(who, 1, %{"one_action" => true}),
               actor()
             )

    assert {:error, :invalid_how_many} =
             Routes.put_route(t.schema_name, "stock", body(who, 2), actor())

    assert {:error, :unknown_user} =
             Routes.put_route(t.schema_name, "stock", body(%{"user_id" => "nope"}, 1), actor())

    assert {:error, :unknown_user} =
             Routes.put_route(
               t.schema_name,
               "stock",
               body(%{"user_id" => Ecto.UUID.generate()}, 1),
               actor()
             )
  end

  test "C-4 every refusal writes nothing" do
    t = tenant!()
    role!(t, "approvers", 2)
    p = t.schema_name
    ok = %{"role" => "approvers"}

    cases = [
      {"stock", "x", :invalid_body},
      {"stock", %{"stages" => [], "reason" => "  "}, :invalid_reason},
      {"stock", %{"stages" => [], "reason" => "r", "tenant_id" => "x"}, :invalid_body},
      {"nomod", body(ok, 1), :unknown_module},
      {"stock",
       %{"stages" => [hd(body(ok, 1)["stages"]), hd(body(ok, 1)["stages"])], "reason" => "r"},
       :too_many_stages},
      {"stock", body(ok, 1, %{"extra" => 1}), :invalid_stage},
      {"stock", body(%{"role" => "a", "user_id" => "b"}, 1), :invalid_stage},
      {"stock", body(ok, 0), :invalid_how_many},
      {"stock", body(ok, 21), :invalid_how_many},
      {"stock", body(ok, "2"), :invalid_how_many},
      {"stock", body(ok, 1, %{"one_action" => "yes"}), :invalid_stage},
      {"stock", body(%{"role" => "ghost"}, 1), :unknown_role}
    ]

    for {mod, b, reason} <- cases do
      assert {:error, ^reason} = Routes.put_route(p, mod, b, actor()), inspect(reason)
    end

    assert rows(t) == [] and audits(t) == []
  end

  test "C-5 a role with fewer holders than N, or none, is refused" do
    t = tenant!()
    role!(t, "one", 1)
    S.grant_role!(t.schema_name, "empty", [])

    assert {:error, :not_enough_holders} =
             Routes.put_route(t.schema_name, "stock", body(%{"role" => "one"}, 2), actor())

    assert {:error, :not_enough_holders} =
             Routes.put_route(t.schema_name, "stock", body(%{"role" => "empty"}, 1), actor())

    assert {:ok, _} =
             Routes.put_route(t.schema_name, "stock", body(%{"role" => "one"}, 1), actor())

    assert rows(t) |> length() == 1
  end

  test "C-6 an equal PUT writes no second audit entry" do
    t = tenant!()
    role!(t, "approvers", 1)
    b = body(%{"role" => "approvers"}, 1)
    assert {:ok, _} = Routes.put_route(t.schema_name, "stock", b, actor())
    assert {:ok, _} = Routes.put_route(t.schema_name, "stock", b, actor())
    assert length(audits(t)) == 1
  end

  test "C-7 an empty stages list deletes the row and audits once" do
    t = tenant!()
    role!(t, "approvers", 1)

    assert {:ok, _} =
             Routes.put_route(t.schema_name, "stock", body(%{"role" => "approvers"}, 1), actor())

    assert {:ok, %{stages: []}} =
             Routes.put_route(
               t.schema_name,
               "stock",
               %{"stages" => [], "reason" => "clean"},
               actor()
             )

    assert rows(t) == []
    assert length(audits(t)) == 2
    assert [%{stages: []}] = Routes.list(t.schema_name)
    # clearing again is an equal PUT: nothing more
    assert {:ok, _} =
             Routes.put_route(
               t.schema_name,
               "stock",
               %{"stages" => [], "reason" => "clean"},
               actor()
             )

    assert length(audits(t)) == 2
  end

  test "C-8 a stored row of an uninstalled module is listed with installed false" do
    t = tenant!()
    install!(t.schema_name, "assets")
    role!(t, "approvers", 1)

    assert {:ok, _} =
             Routes.put_route(t.schema_name, "assets", body(%{"role" => "approvers"}, 1), actor())

    Repo.update_all(
      from(m in TenantModule, where: m.module_id == "assets"),
      [set: [status: :uninstalled]],
      prefix: t.schema_name
    )

    list = Routes.list(t.schema_name)
    assert %{installed: false, stages: [_]} = Enum.find(list, &(&1.module_id == "assets"))
    assert %{installed: true} = Enum.find(list, &(&1.module_id == "stock"))
  end

  test "C-9 the counting rule" do
    stage = %{"how_many" => 2}
    a = Ecto.UUID.generate()
    b = Ecto.UUID.generate()
    ok = fn u -> %{user_id: u, decision: :approve} end
    no = fn u -> %{user_id: u, decision: :reject} end

    assert Routes.stage_complete?(stage, []) == :open
    assert Routes.stage_complete?(stage, [ok.(a)]) == :open
    assert Routes.stage_complete?(stage, [ok.(a), ok.(a)]) == :open
    assert Routes.stage_complete?(stage, [ok.(a), ok.(b)]) == :complete
    assert Routes.stage_complete?(stage, [ok.(a), no.(b)]) == :rejected
    assert Routes.stage_complete?(stage, [no.(a)]) == :rejected
  end

  test "C-10 a route of tenant A is absent from tenant B" do
    a = tenant!()
    b = tenant!()
    role!(a, "approvers", 1)

    assert {:ok, _} =
             Routes.put_route(a.schema_name, "stock", body(%{"role" => "approvers"}, 1), actor())

    assert [%{stages: []}] = Routes.list(b.schema_name)
    assert rows(b) == []
  end
end

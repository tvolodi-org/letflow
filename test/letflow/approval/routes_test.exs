defmodule Letflow.Approval.RoutesTest do
  @moduledoc """
  T-4219 (BP-PLATFORM-39 part A): `Letflow.Approval.Routes` and its table. IDs C-1..C-10 of the design:
  C-1 empty list, C-2 role stage, C-3 person stage, C-4 refusal order, C-5 holders, C-6 equal PUT,
  C-7 clear, C-8 uninstalled module, C-9 counting rule, C-10 tenant isolation, M-1 table. T-4220 (BP-PLATFORM-40 part 2A): C-11..C-20,
  several ordered stages, `stage_conflict`, `route_state/2`.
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
      {"stock", %{"stages" => List.duplicate(hd(body(ok, 1)["stages"]), 6), "reason" => "r"},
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

  defp person_stage(u, extra \\ %{}),
    do: Map.merge(%{"who" => %{"user_id" => u.id}, "how_many" => 1}, extra)

  defp stages_body(stages), do: %{"stages" => stages, "reason" => "UAT"}

  defp three_stages(t) do
    [
      S.insert_user!(t.schema_name, "s1"),
      S.insert_user!(t.schema_name, "s2"),
      S.insert_user!(t.schema_name, "s3")
    ]
  end

  test "C-11 C-12 three stages are stored in order; an equal save writes nothing" do
    t = tenant!()
    role!(t, "approvers", 2)
    [u1, _u2, u3] = three_stages(t)

    stages = [
      person_stage(u1),
      %{"who" => %{"role" => "approvers"}, "how_many" => 2},
      person_stage(u3, %{"one_action" => true})
    ]

    assert {:ok, %{stages: saved}} =
             Routes.put_route(t.schema_name, "stock", stages_body(stages), actor())

    assert Enum.map(saved, & &1["how_many"]) == [1, 2, 1]

    assert Enum.all?(
             saved,
             &(Map.keys(&1) |> Enum.sort() == [
                 "distinct_from_earlier",
                 "how_many",
                 "one_action",
                 "who"
               ])
           )

    assert [%{stages: ^saved}] =
             Enum.filter(Routes.list(t.schema_name), &(&1.module_id == "stock"))

    assert length(audits(t)) == 1

    assert {:ok, _} = Routes.put_route(t.schema_name, "stock", stages_body(stages), actor())
    assert length(audits(t)) == 1
  end

  test "C-13 C-14 six stages and a bad third stage write nothing" do
    t = tenant!()
    [u1, u2, _] = three_stages(t)
    six = List.duplicate(person_stage(u1), 6)

    assert {:error, :too_many_stages} =
             Routes.put_route(t.schema_name, "stock", stages_body(six), actor())

    bad = [person_stage(u1), person_stage(u2), person_stage(u1, %{"how_many" => 0})]

    assert {:error, :invalid_how_many} =
             Routes.put_route(t.schema_name, "stock", stages_body(bad), actor())

    assert rows(t) == []
    assert audits(t) == []
  end

  test "C-15 distinct_from_earlier: type, conflict, and the allowed repeat" do
    t = tenant!()
    [u1, u2, _] = three_stages(t)

    assert {:error, :invalid_stage} =
             Routes.put_route(
               t.schema_name,
               "stock",
               stages_body([person_stage(u1, %{"distinct_from_earlier" => "yes"})]),
               actor()
             )

    assert {:error, :stage_conflict} =
             Routes.put_route(
               t.schema_name,
               "stock",
               stages_body([
                 person_stage(u1),
                 person_stage(u1, %{"distinct_from_earlier" => true})
               ]),
               actor()
             )

    assert {:error, :stage_conflict} =
             Routes.put_route(
               t.schema_name,
               "stock",
               stages_body([
                 person_stage(u1),
                 person_stage(u2),
                 person_stage(%{id: String.upcase(u1.id)}, %{"distinct_from_earlier" => true})
               ]),
               actor()
             )

    assert rows(t) == []

    assert {:ok, _} =
             Routes.put_route(
               t.schema_name,
               "stock",
               stages_body([
                 person_stage(u1),
                 person_stage(u1, %{"distinct_from_earlier" => false})
               ]),
               actor()
             )

    assert [_] = rows(t)
  end

  test "C-16 a later stage with an unknown role or too few holders is refused" do
    t = tenant!()
    role!(t, "approvers", 1)
    [u1, _, _] = three_stages(t)

    assert {:error, :unknown_role} =
             Routes.put_route(
               t.schema_name,
               "stock",
               stages_body([person_stage(u1), %{"who" => %{"role" => "ghost"}, "how_many" => 1}]),
               actor()
             )

    assert {:error, :not_enough_holders} =
             Routes.put_route(
               t.schema_name,
               "stock",
               stages_body([
                 person_stage(u1),
                 %{"who" => %{"role" => "approvers"}, "how_many" => 2}
               ]),
               actor()
             )

    assert rows(t) == []
  end

  test "C-17 a stored three-key row is normalised to four keys on save" do
    t = tenant!()
    [u1, _, _] = three_stages(t)
    {:ok, tid} = Letflow.TenantProvisioning.tenant_id_for_schema_name(t.schema_name)
    old = %{"who" => %{"user_id" => u1.id}, "how_many" => 1, "one_action" => false}

    Repo.insert!(
      %Route{tenant_id: tid, module_id: "stock", stages: [old], changed_by: u1.id, reason: "old"},
      prefix: t.schema_name
    )

    assert {:ok, _} = Routes.put_route(t.schema_name, "stock", stages_body([old]), actor())
    assert [%Route{stages: [%{"distinct_from_earlier" => false}]}] = rows(t)
    assert length(audits(t)) == 1
  end

  defp ok(stage, u), do: %{stage: stage, user_id: u, decision: :approve}
  defp no(stage, u), do: %{stage: stage, user_id: u, decision: :reject}

  test "C-18 route_state walks the stages in order; a no stops the route" do
    [a, b, c] = for _ <- 1..3, do: Ecto.UUID.generate()
    stages = [%{"how_many" => 1}, %{"how_many" => 2}, %{"how_many" => 1}]

    assert Routes.route_state([], []) == :no_route
    assert Routes.route_state(stages, []) == {:at_stage, 0}
    assert Routes.route_state(stages, [ok(0, a)]) == {:at_stage, 1}
    assert Routes.route_state(stages, [ok(0, a), ok(1, b)]) == {:at_stage, 1}
    assert Routes.route_state(stages, [ok(0, a), ok(1, b), ok(1, b)]) == {:at_stage, 1}
    assert Routes.route_state(stages, [ok(0, a), ok(1, b), ok(1, c)]) == {:at_stage, 2}
    assert Routes.route_state(stages, [ok(0, a), ok(1, b), ok(1, c), ok(2, a)]) == :complete
    assert Routes.route_state(stages, [ok(0, a), no(1, b)]) == {:rejected, 1}
    assert Routes.route_state(stages, [ok(0, a), no(1, b), ok(2, c)]) == {:rejected, 1}
  end

  test "C-19 route_state ignores out-of-order and unknown stages; honours distinct_from_earlier" do
    [a, b] = for _ <- 1..2, do: Ecto.UUID.generate()
    plain = [%{"how_many" => 1}, %{"how_many" => 1}]
    distinct = [%{"how_many" => 1}, %{"how_many" => 1, "distinct_from_earlier" => true}]

    assert Routes.route_state(plain, [ok(1, b)]) == {:at_stage, 0}
    assert Routes.route_state(plain, [ok(0, a), ok(1, b), ok(7, a)]) == :complete
    assert Routes.route_state(plain, [ok(0, a), ok(1, a)]) == :complete
    assert Routes.route_state(distinct, [ok(0, a), ok(1, a)]) == {:at_stage, 1}
    assert Routes.route_state(distinct, [ok(0, a), ok(1, b)]) == :complete
  end

  test "C-20 a three-stage route of tenant A is absent from tenant B" do
    a = tenant!()
    b = tenant!()
    [u1, u2, u3] = three_stages(a)

    assert {:ok, _} =
             Routes.put_route(
               a.schema_name,
               "stock",
               stages_body([person_stage(u1), person_stage(u2), person_stage(u3)]),
               actor()
             )

    assert [%{stages: []}] = Routes.list(b.schema_name)
    assert rows(b) == []
  end
end

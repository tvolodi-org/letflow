defmodule Letflow.Modules.Hr.SeriesTest do
  @moduledoc """
  T-4430 (HR slice H2, build row W2; design `docs/bp/hr/h2-order-engine.md` 4.2, 6 and 7,
  BP-HR-24): the numbering of the HR series for the Chief HR Officer.

  Tests: S-1 the three series with their last used number and the next one; S-2 a counter the
  officer set moves the last used number; S-3 the gap log holds the lines of the HR series only;
  S-4 a caller without `:HrAccess` is refused; S-5 another tenant never sees the numbering of this
  one (INV-10).

  `async: false`: tenant provisioning switches the sandbox to `:auto` and the install runs DDL.
  Invented people only (D-261).
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.TenantGrants
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.NumberSequences
  alias Letflow.NumberSequences.GapLog
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4430-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4430-b")

    on_exit(fn ->
      for t <- [a, b] do
        Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(x in SolutionPackArtefactBase, where: x.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^t.tenant_id))
      end
    end)

    for t <- [a, b] do
      {:ok, _} = EventTypes.seed!(t.schema_name)
      assert install(t.tenant_id, "org").status == 201
      assert install(t.tenant_id, "hr").status == 201
    end

    officer = user!(a.schema_name)

    {:ok, _} =
      TenantGrants.put_role(a.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: officer.id})

    officer_b = user!(b.schema_name)

    {:ok, _} =
      TenantGrants.put_role(b.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: officer_b.id})

    {:ok, a: a, b: b, o: officer.id, ob: officer_b.id, other: user!(a.schema_name).id}
  end

  test "S-1: the three HR series with their last used number and the next one", ctx do
    %{a: a, o: o} = ctx
    body = body_of(hr_call(a, :get, "/series", o))

    assert length(body["series"]) == 3

    assert %{"series" => "ls", "letters" => "Л/С", "counter" => 0, "next_number" => 1} =
             ls =
             Enum.find(body["series"], &(&1["series"] == "ls"))

    assert %{"series" => "k", "letters" => "К"} =
             Enum.find(body["series"], &(&1["series"] == "k"))

    assert %{"series" => "p", "letters" => "П"} =
             Enum.find(body["series"], &(&1["series"] == "p"))

    assert ls["key"] == "hr.order.ls"
    assert ls["period"] == "none"
    assert body["gap_log"] == []
  end

  test "S-2: the counter the officer set is the last used number, the next one follows it", ctx do
    %{a: a, o: o} = ctx

    assert {:ok, %{old: 0, new: 5}} =
             NumberSequences.set_counter(
               "hr.order.ls",
               5,
               "UAT: the register was checked",
               %{user_id: o},
               a.schema_name
             )

    ls = Enum.find(body_of(hr_call(a, :get, "/series", o))["series"], &(&1["series"] == "ls"))
    assert ls["counter"] == 5
    assert ls["next_number"] == 6
  end

  test "S-3: the gap log holds the lines of the HR series only", ctx do
    %{a: a, o: o} = ctx
    definition = definition(a, "hr.order.ls")

    gap!(a, definition, "hr_order_reg_ls", 3, "gap")
    gap!(a, definition, "hr_order_reg_ls", 4, "returned")
    gap!(a, definition, "hr_contract_register", 7, "gap")

    lines = body_of(hr_call(a, :get, "/series", o))["gap_log"]
    assert length(lines) == 2
    assert Enum.map(lines, & &1["number"]) == [4, 3]
    assert Enum.all?(lines, &(&1["series"] == "ls"))
    assert Enum.find(lines, &(&1["number"] == 4))["outcome"] == "returned"
  end

  test "S-4: a caller without HrAccess is refused", ctx do
    %{a: a, other: other, o: o} = ctx
    assert hr_call_as(a, :get, "/series", other, ["TENANT_ADMIN"]).status == 403
    assert hr_call(a, :get, "/series", o).status == 200
  end

  test "S-5: another tenant sees the numbering of its own company only", ctx do
    %{a: a, b: b, o: o, ob: ob} = ctx

    assert {:ok, %{new: 9}} =
             NumberSequences.set_counter("hr.order.k", 9, "UAT", %{user_id: o}, a.schema_name)

    assert Enum.find(body_of(hr_call(a, :get, "/series", o))["series"], &(&1["series"] == "k"))[
             "counter"
           ] == 9

    k_b = Enum.find(body_of(hr_call(b, :get, "/series", ob))["series"], &(&1["series"] == "k"))
    assert k_b["counter"] == 0
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4430 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4430-install-trace")
    |> Letflow.Routers.TenantModules.call(@install_opts)
  end

  defp user!(schema) do
    n = System.unique_integer([:positive])

    %User{}
    |> User.create_changeset(%{
      "username" => "officer#{n}",
      "email" => "officer#{n}@example.test",
      "display_name" => "Invented Person #{n}"
    })
    |> Repo.insert!(prefix: schema)
  end

  defp hr_call(t, method, path, user_id, body \\ %{}),
    do: hr_call_as(t, method, path, user_id, ["TASK_WORKER"], body)

  defp hr_call_as(t, method, path, user_id, roles, body \\ %{}) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4430-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  defp definition(t, key) do
    t.schema_name
    |> NumberSequences.list_definitions()
    |> Enum.find(&(&1.key == key))
  end

  defp gap!(t, definition, entity_type, number, outcome) do
    Repo.insert!(
      %GapLog{
        id: Ecto.UUID.generate(),
        tenant_id: t.tenant_id,
        sequence_id: definition.id,
        period: definition.period,
        number: number,
        formatted: "HR-0#{number}",
        entity_type: entity_type,
        record_id: Ecto.UUID.generate(),
        outcome: outcome,
        actor_id: Ecto.UUID.generate(),
        inserted_at: DateTime.utc_now()
      },
      prefix: t.schema_name
    )
  end
end

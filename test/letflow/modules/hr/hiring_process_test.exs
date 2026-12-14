defmodule Letflow.Modules.Hr.HiringProcessTest do
  @moduledoc """
  T-4436 (HR slice H3, build task B3; design `docs/bp/hr/h3-hiring.md` sections 3 to 5): the
  hiring process `hr_hiring` and the "probation passed" mark.

  `async: false` (tenant provisioning). Invented people only (D-261).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.HrOfficers, as: Officers
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Records
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4436-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4436-b")

    on_exit(fn ->
      for t <- [a, b] do
        Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(x in SolutionPackArtefactBase, where: x.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^t.tenant_id))
      end
    end)

    officers =
      for t <- [a, b] do
        {:ok, _} = EventTypes.seed!(t.schema_name)
        assert install(t.tenant_id, "org").status == 201
        assert install(t.tenant_id, "hr").status == 201
        officer = user!(t.schema_name)
        {:ok, _} = Officers.put(t.schema_name, [officer.id], "test", %{user_id: officer.id})
        officer.id
      end

    [o, ob] = officers
    {:ok, a: a, b: b, o: o, ob: ob, other: user!(a.schema_name).id}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4436 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4436-install-trace")
    |> Letflow.Routers.TenantModules.call(@install_opts)
  end

  defp user!(schema) do
    n = System.unique_integer([:positive])

    %User{}
    |> User.create_changeset(%{
      "username" => "hr4436#{n}",
      "email" => "hr4436#{n}@example.test",
      "display_name" => "Invented Person #{n}"
    })
    |> Repo.insert!(prefix: schema)
  end

  defp hr_call(t, method, path, user_id, body \\ %{}) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: ["TENANT_ADMIN"]})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4436-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp ok!(conn, status) do
    assert conn.status == status, "#{conn.status}: #{conn.resp_body}"
    Jason.decode!(conn.resp_body)
  end

  defp refused!(conn, code) do
    assert conn.status == 422, "#{conn.status}: #{conn.resp_body}"
    assert conn.resp_body =~ code
  end

  defp put!(schema, type, fv) do
    attrs = %{
      entity_type: type,
      field_values: fv,
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: invented record)
    {:ok, %{record: r}} = Records.create_record(attrs, schema, ManagedTypes.owner_for!(Hr))
    r.record_id
  end

  # An invented candidate card with its org employee, made through the org API.
  defp candidate!(t) do
    n = System.unique_integer([:positive])
    o = fn -> %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()} end
    schema = t.schema_name
    bin = String.pad_leading("#{n}", 12, "1")

    {:ok, le} =
      Org.create_legal_entity(
        schema,
        %{"code" => "LE#{n}", "name" => "Co #{n}", "bin" => bin},
        o.()
      )

    {:ok, site} =
      Org.create_site(
        schema,
        %{"code" => "S#{n}", "name" => "Site", "legal_entity_id" => le["record_id"]},
        o.()
      )

    {:ok, unit} =
      Org.create_unit(
        schema,
        %{
          "code" => "U#{n}",
          "name" => "Unit",
          "legal_entity_id" => le["record_id"],
          "site_id" => site["record_id"]
        },
        o.()
      )

    {:ok, emp} =
      Org.create_employee(
        schema,
        %{
          "code" => "E#{n}",
          "full_name" => "Invented Person #{n}",
          "org_unit_id" => unit["record_id"]
        },
        o.()
      )

    put!(schema, "hr_employee_card", %{
      "org_employee_id" => emp["record_id"],
      "surname" => "Testov#{n}",
      "name" => "Aman",
      "gender" => "male",
      "status" => "candidate"
    })
  end

  defp contract!(t, card, state) do
    put!(t.schema_name, "hr_contract", %{
      "employee_id" => card,
      "contract_date" => "2026-03-01",
      "kind" => "open_ended",
      "start_date" => "2026-03-15",
      "position_id" => Ecto.UUID.generate(),
      "unit_id" => Ecto.UUID.generate(),
      "salary" => 250_000,
      "probation_months" => 3,
      "probation_from" => "2026-03-15",
      "probation_to" => "2026-06-15",
      "state" => state
    })
  end

  defp start!(t, o), do: ok!(hr_call(t, :post, "/hirings", o), 201)["id"]

  defp step(t, o, id, step, body \\ %{}),
    do: hr_call(t, :post, "/hirings/#{id}/steps/#{step}/complete", o, body)

  defp skip(t, o, id, step, body),
    do: hr_call(t, :post, "/hirings/#{id}/steps/#{step}/not-needed", o, body)

  defp states(view), do: Enum.map(view["steps"], & &1["state"])

  defp card(t, o, id), do: ok!(hr_call(t, :get, "/employees/#{id}", o), 200)

  defp hiring_order!(t, o, cand, contract) do
    ok!(
      hr_call(t, :post, "/orders", o, %{
        "kind" => "hiring",
        "order_date" => Date.to_iso8601(Date.utc_today()),
        "basis" => "Labour contract",
        "employees" => [cand],
        "body" => %{"contract_id" => contract}
      }),
      201
    )["record_id"]
  end

  test "P-1: five steps in order; the order approval completes step 3; the hiring closes", ctx do
    %{a: a, o: o} = ctx
    cand = candidate!(a)
    id = start!(a, o)

    view = ok!(hr_call(a, :get, "/hirings/#{id}", o), 200)
    assert view["state"] == "open"
    assert view["next_step"] == "application"
    assert states(view) == ["open", "pending", "pending", "pending", "pending"]

    view = ok!(step(a, o, id, "application", %{"employee_id" => cand}), 200)
    assert view["employee_id"] == cand
    assert view["next_step"] == "contract"

    refused!(step(a, o, id, "contract"), "step_evidence_missing")
    k = contract!(a, cand, "approved")
    assert ok!(step(a, o, id, "contract"), 200)["next_step"] == "hiring_order"

    refused!(step(a, o, id, "hiring_order"), "step_evidence_missing")
    order = hiring_order!(a, o, cand, k)
    ok!(hr_call(a, :post, "/orders/#{order}/approve", o), 200)

    assert ok!(hr_call(a, :get, "/hirings/#{id}", o), 200)["next_step"] == "deductions"
    assert card(a, o, cand)["probation_end_date"] == "2026-06-15"

    refused!(step(a, o, id, "deductions"), "step_evidence_missing")

    ok!(
      hr_call(a, :put, "/employees/#{cand}/deductions", o, %{
        "tax_deduction_1" => true,
        "tax_deduction_statement_date" => "2026-03-02"
      }),
      200
    )

    assert ok!(step(a, o, id, "deductions"), 200)["next_step"] == "personal_sheet"
    view = ok!(step(a, o, id, "personal_sheet"), 200)
    assert view["state"] == "closed"
    assert view["next_step"] == nil
    assert states(view) == List.duplicate("done", 5)
    assert [%{"id" => ^id}] = ok!(hr_call(a, :get, "/hirings", o), 200)["items"]
  end

  test "P-2: not needed with a reason; step 3 cannot be; only the current step moves", ctx do
    %{a: a, o: o} = ctx
    cand = candidate!(a)
    id = start!(a, o)

    refused!(skip(a, o, id, "contract", %{"reason" => "early"}), "step_not_current")
    refused!(skip(a, o, id, "application", %{"employee_id" => cand}), "field_invalid")

    refused!(
      skip(a, o, id, "application", %{"employee_id" => cand, "reason" => "  "}),
      "field_invalid"
    )

    refused!(skip(a, o, id, "application", %{"reason" => "none"}), "field_invalid")

    long = %{"employee_id" => cand, "reason" => String.duplicate("a", 501)}
    refused!(skip(a, o, id, "application", long), "field_invalid")
    refused!(skip(a, o, id, "application", [1]), "field_invalid")

    body = %{"employee_id" => cand, "reason" => "Came by referral"}
    view = ok!(skip(a, o, id, "application", body), 200)
    assert [%{"state" => "not_needed", "reason" => "Came by referral"} | _] = view["steps"]

    ok!(skip(a, o, id, "contract", %{"reason" => "Signed earlier"}), 200)
    refused!(skip(a, o, id, "hiring_order", %{"reason" => "x"}), "step_required")
    assert ok!(hr_call(a, :get, "/hirings/#{id}", o), 200)["next_step"] == "hiring_order"
  end

  test "P-3: the application takes a candidate card of this tenant, bound once", ctx do
    %{a: a, b: b, o: o, ob: ob} = ctx
    cand = candidate!(a)
    first = start!(a, o)
    second = start!(a, o)

    refused!(step(a, o, first, "application"), "field_invalid")

    refused!(
      step(a, o, first, "application", %{"employee_id" => candidate!(b)}),
      "step_evidence_missing"
    )

    ok!(step(a, o, first, "application", %{"employee_id" => cand}), 200)
    refused!(step(a, o, second, "application", %{"employee_id" => cand}), "already_hiring")

    assert hr_call(b, :get, "/hirings/#{first}", ob).status == 404
    assert hr_call(b, :post, "/hirings/#{first}/steps/contract/complete", ob).status == 404
    assert hr_call(a, :get, "/hirings/nonsense", o).status == 404
    assert ok!(hr_call(b, :get, "/hirings", ob), 200)["items"] == []
  end

  test "P-4: a user who is not a Chief HR Officer is refused every hiring route", ctx do
    %{a: a, o: o, other: other} = ctx
    id = start!(a, o)

    for {method, path} <- [
          {:get, "/hirings"},
          {:post, "/hirings"},
          {:get, "/hirings/#{id}"},
          {:post, "/hirings/#{id}/steps/application/complete"},
          {:post, "/hirings/#{id}/steps/application/not-needed"},
          {:post, "/employees/#{id}/probation-passed"}
        ] do
      assert hr_call(a, method, path, other).status == 403, "#{method} #{path}"
    end
  end

  test "P-5: probation passed is marked once, on a working card with a probation", ctx do
    %{a: a, b: b, o: o, ob: ob} = ctx
    cand = candidate!(a)
    path = "/employees/#{cand}/probation-passed"
    refused!(hr_call(a, :post, path, o), "not_working")

    order = hiring_order!(a, o, cand, contract!(a, cand, "approved"))
    ok!(hr_call(a, :post, "/orders/#{order}/approve", o), 200)

    assert hr_call(b, :post, path, ob).status == 404
    view = ok!(hr_call(a, :post, path, o), 200)
    assert view["probation_passed_date"] == Date.to_iso8601(Date.utc_today())
    assert view["probation_passed_by"] == o
    refused!(hr_call(a, :post, path, o), "already_passed")

    log = ok!(hr_call(a, :get, "/employees/#{cand}/history", o), 200)["items"]
    assert Enum.any?(log, &(&1["field"] == "probation_passed_date"))

    cancel =
      ok!(
        hr_call(a, :post, "/orders/#{order}/cancel", o, %{
          "reason" => "Mistake",
          "basis" => "Note"
        }),
        201
      )

    ok!(hr_call(a, :post, "/orders/#{cancel["record_id"]}/approve", o), 200)
    view = card(a, o, cand)
    refute Map.has_key?(view, "probation_end_date")
    refute Map.has_key?(view, "probation_passed_date")
    refused!(hr_call(a, :post, path, o), "not_working")
  end

  test "P-6: a working card without a probation cannot be marked", ctx do
    %{a: a, o: o} = ctx
    cand = candidate!(a)
    {:ok, rec} = Letflow.Modules.ReadApi.lookup(a.schema_name, cand, ["hr_employee_card"])

    attrs = %{
      entity_type: "hr_employee_card",
      record_id: cand,
      field_values: rec |> Map.drop(["record_id", "entity_type"]) |> Map.put("status", "working"),
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: a working card)
    {:ok, _} = Records.update_record(attrs, a.schema_name, ManagedTypes.owner_for!(Hr))
    refused!(hr_call(a, :post, "/employees/#{cand}/probation-passed", o), "no_probation")
  end
end

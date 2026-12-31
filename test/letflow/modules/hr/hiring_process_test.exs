defmodule Letflow.Modules.Hr.HiringProcessTest do
  @moduledoc """
  T-4436 (HR slice H3, build task B3; design `docs/bp/hr/h3-hiring.md` sections 3 to 5): the
  hiring process `hr_hiring` and the "probation passed" mark.

  `async: false` (tenant provisioning). Invented people only (D-261).
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.TenantGrants
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Engine
  alias Letflow.Engine.Task, as: EngineTask
  alias Letflow.Entities.Records
  alias Letflow.EventStore.InstanceProjection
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
        # T-4555: the HR permission is granted to a ROLE; the officer holds that role.
        {:ok, _} =
          TenantGrants.put_role(t.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: officer.id})

        holds_role!(officer.id, ["TASK_WORKER"])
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
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles_of(user_id)})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4436-trace")
    |> HrRouter.call(@hr_opts)
  end

  # The roles of a caller: the officer holds the role that carries the HR permission, every
  # other caller is a tenant administrator without the grant.
  # `:persistent_term`, not the process dictionary: a route can be called from a `Task`.
  defp holds_role!(user_id, roles) do
    :persistent_term.put({__MODULE__, user_id}, roles)
    on_exit(fn -> :persistent_term.erase({__MODULE__, user_id}) end)
  end

  defp roles_of(user_id), do: :persistent_term.get({__MODULE__, user_id}, ["TENANT_ADMIN"])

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
        "order_date" => Date.to_iso8601(Letflow.HrYearClock.today()),
        "basis" => "Labour contract",
        "employees" => [cand],
        "body" => %{"contract_id" => contract}
      }),
      201
    )["record_id"]
  end

  # The contracts of a tenant (the records of the type `hr_contract`).
  defp contracts(t) do
    from(r in Letflow.Entities.Record.Latest,
      where: r.entity_type == "hr_contract" and not r.deleted
    )
    |> Repo.all(prefix: t.schema_name)
    |> Enum.map(& &1.field_values)
  end

  defp contract_ids(t) do
    from(r in Letflow.Entities.Record.Latest,
      where: r.entity_type == "hr_contract" and not r.deleted,
      select: r.record_id
    )
    |> Repo.all(prefix: t.schema_name)
  end

  # The attributes of a contract, as the form of the panel sends them (T-4440, build row B9).
  defp contract_attrs(over \\ %{}) do
    Map.merge(
      %{
        "kind" => "open_ended",
        "contract_date" => "2026-03-01",
        "start_date" => "2026-03-15",
        "unit_id" => Ecto.UUID.generate(),
        "position_id" => Ecto.UUID.generate(),
        "work_place" => "Almaty",
        "salary" => "250000",
        "probation_months" => 3,
        "probation_from" => "2026-03-15",
        "probation_to" => "2026-06-15"
      },
      over
    )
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

  test "mine=true lists only the open hirings the caller started", ctx do
    %{a: a, o: o, other: other} = ctx
    holds_role!(other, ["TASK_WORKER"])
    mine = start!(a, o)
    theirs = start!(a, other)

    ids = fn conn -> for %{"id" => id} <- ok!(conn, 200)["items"], do: id end
    assert ids.(hr_call(a, :get, "/hirings?mine=true", o)) == [mine]
    assert ids.(hr_call(a, :get, "/hirings?mine=true", other)) == [theirs]
    assert Enum.sort(ids.(hr_call(a, :get, "/hirings", o))) == Enum.sort([mine, theirs])

    ok!(
      hr_call(a, :post, "/hirings/#{mine}/cancel", o, %{
        "order_date" => "2026-06-15",
        "reason" => "not needed"
      }),
      200
    )

    assert ids.(hr_call(a, :get, "/hirings?mine=true", o)) == []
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
          {:post, "/hirings/#{id}/cancel"},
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
          "order_date" => "2026-06-15",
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

  # A call of the generic tasks or instances router, as a tenant administrator WITHOUT the HR grant.
  defp generic(t, router, path, user_id, body) do
    conn(:post, path)
    |> Map.put(:body_params, body)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: ["TENANT_ADMIN"]})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4436-generic-trace")
    |> router.call(router.init([]))
  end

  defp pending!(t, id) do
    Repo.one!(from(x in EngineTask, where: x.instance_id == ^id and x.status == :pending),
      prefix: t.schema_name
    )
  end

  test "P-7: the generic task routes do not move a hiring step", ctx do
    %{a: a, o: o, other: other} = ctx
    id = start!(a, o)
    task = pending!(a, id)

    for {path, body} <- [
          {"/#{task.id}/claim", %{}},
          {"/#{task.id}/assign", %{"user_id" => other}},
          {"/#{task.id}/reassign", %{"user_id" => other}},
          {"/#{task.id}/complete", %{"hiring_order_state" => "not_needed"}}
        ] do
      conn = generic(a, Letflow.Routers.Tasks, path, other, body)
      assert conn.status == 404, "#{path}: #{conn.status} #{conn.resp_body}"
    end

    assert %{assignee_type: "ROLE", status: :pending} = pending!(a, id)
    assert ok!(hr_call(a, :get, "/hirings/#{id}", o), 200)["next_step"] == "application"
  end

  test "P-8: only the HR module starts a hiring", ctx do
    %{a: a, o: o, other: other} = ctx
    id = start!(a, o)

    body = %{"definition_name" => "hr_hiring", "initial_variables" => %{}}
    conn = generic(a, Letflow.Routers.Instances, "/", other, body)
    assert conn.status == 404, "#{conn.status} #{conn.resp_body}"

    attrs = %{
      definition_name: "hr_hiring",
      initial_variables: %{},
      actor_id: other,
      idempotency_key: Ecto.UUID.generate()
    }

    assert {:error, _} = Engine.create(attrs, prefix: a.schema_name)
    assert [%{"id" => ^id}] = ok!(hr_call(a, :get, "/hirings", o), 200)["items"]
  end

  test "P-9: a NUL in the reason is refused; a cancelled hiring is not open", ctx do
    %{a: a, o: o} = ctx
    cand = candidate!(a)
    id = start!(a, o)

    body = %{"employee_id" => cand, "reason" => "a" <> <<0>> <> "b"}
    refused!(skip(a, o, id, "application", body), "field_invalid")
    assert skip(a, o, Ecto.UUID.generate(), "hiring_order", %{"reason" => "x"}).status == 404

    attrs = %{actor_id: o, reason: "test", idempotency_key: Ecto.UUID.generate()}
    {:ok, _} = Engine.cancel_instance(id, attrs, prefix: a.schema_name)

    view = ok!(hr_call(a, :get, "/hirings/#{id}", o), 200)
    assert view["state"] == "cancelled"
    assert view["next_step"] == nil
    assert states(view) == List.duplicate("pending", 5)
    refused!(step(a, o, id, "application", %{"employee_id" => cand}), "step_not_current")
  end

  test "P-10: a tenant's own hr_hiring is no hiring (409); a long list says truncated", ctx do
    %{a: a, b: b, o: o, ob: ob, other: other} = ctx

    draft =
      Repo.one!(from(d in ProcessDefinition, where: d.name == "hr_hiring"), prefix: b.schema_name)

    # The tenant's own version: the same graph without the module mark, no owner stamp.
    nodes = Enum.map(draft.graph["nodes"], &Map.delete(&1, "attributes"))

    Repo.insert!(
      %{
        draft
        | id: Ecto.UUID.generate(),
          version: "9.0.0",
          status: :active,
          graph: Map.put(draft.graph, "nodes", nodes),
          owner_module: nil,
          owner_module_version: nil,
          owner_manifest_hash: nil,
          owner_body_hash: nil,
          __meta__: Ecto.put_meta(%ProcessDefinition{}, prefix: b.schema_name).__meta__
      },
      prefix: b.schema_name
    )

    conn = hr_call(b, :post, "/hirings", ob)
    assert conn.status == 409, "#{conn.status} #{conn.resp_body}"
    assert conn.resp_body =~ "definition_not_active"

    attrs = %{
      definition_name: "hr_hiring",
      initial_variables: %{},
      actor_id: other,
      idempotency_key: Ecto.UUID.generate()
    }

    {:ok, _} = Engine.create(attrs, prefix: b.schema_name)
    assert ok!(hr_call(b, :get, "/hirings", ob), 200)["items"] == []

    id = start!(a, o)
    row = Repo.get!(InstanceProjection, id, prefix: a.schema_name)
    fields = Map.take(row, InstanceProjection.__schema__(:fields))
    rows = for _ <- 1..200, do: %{fields | instance_id: Ecto.UUID.generate()}
    Repo.insert_all(InstanceProjection, rows, prefix: a.schema_name)

    view = ok!(hr_call(a, :get, "/hirings", o), 200)
    assert view["truncated"]
    assert length(view["items"]) == 200
  end

  defp cancel(t, o, id, body \\ %{"reason" => "The candidate withdrew"}),
    do: hr_call(t, :post, "/hirings/#{id}/cancel", o, body)

  defp application!(t, card, state),
    do:
      put!(t.schema_name, "hr_hiring_application", %{
        "employee_id" => card,
        "application_date" => "2026-03-01",
        "state" => state
      })

  defp live?(t, type, id),
    do: match?({:ok, _}, Letflow.Modules.ReadApi.lookup(t.schema_name, id, [type]))

  test "C-1: a cancelled hiring is closed with its reason; only its drafts are deleted", ctx do
    %{a: a, o: o} = ctx
    cand = candidate!(a)
    bystander = candidate!(a)
    id = start!(a, o)
    ok!(step(a, o, id, "application", %{"employee_id" => cand}), 200)

    approved_contract = contract!(a, cand, "approved")
    draft_contract = contract!(a, cand, "draft")
    draft_application = application!(a, cand, "draft")
    draft_order = hiring_order!(a, o, cand, approved_contract)
    other_contract = contract!(a, bystander, "draft")
    other_order = hiring_order!(a, o, bystander, contract!(a, bystander, "approved"))

    view = ok!(cancel(a, o, id), 200)
    assert view["state"] == "cancelled"
    assert view["next_step"] == nil
    assert view["employee_id"] == cand

    assert %{"by" => ^o, "reason" => "The candidate withdrew", "at" => at} = view["cancellation"]
    assert {:ok, _, _} = DateTime.from_iso8601(at)

    # The officer is named by the display name the server resolved, so the screen shows a person and
    # never the raw id (the rule 5 of the design system).
    assert %{"by_name" => by_name} = view["cancellation"]
    assert by_name =~ "Invented Person"

    refute live?(a, "hr_contract", draft_contract)
    refute live?(a, "hr_hiring_application", draft_application)
    refute live?(a, "hr_order", draft_order)
    assert live?(a, "hr_contract", approved_contract)
    assert live?(a, "hr_contract", other_contract)
    assert live?(a, "hr_order", other_order)
    assert card(a, o, cand)["status"] == "candidate"

    assert [%{"id" => ^id, "state" => "cancelled", "cancellation" => %{"by" => ^o}}] =
             ok!(hr_call(a, :get, "/hirings", o), 200)["items"]

    assert ok!(hr_call(a, :get, "/hirings/#{id}", o), 200) == view

    refused!(cancel(a, o, id), "hiring_not_open")
    refused!(step(a, o, id, "contract"), "step_not_current")

    # The card is free for a new hiring.
    second = start!(a, o)
    ok!(step(a, o, second, "application", %{"employee_id" => cand}), 200)
  end

  test "C-2: a hiring without a candidate is cancelled; a bad body or id changes nothing", ctx do
    %{a: a, b: b, o: o, ob: ob} = ctx
    id = start!(a, o)

    for body <- [
          %{},
          %{"reason" => "  "},
          %{"reason" => 5},
          %{"reason" => String.duplicate("a", 501)},
          %{"reason" => "a" <> <<0>>},
          %{"reason" => "x", "tenant_id" => b.tenant_id},
          [1]
        ] do
      refused!(cancel(a, o, id, body), "field_invalid")
    end

    assert cancel(b, ob, id).status == 404
    assert cancel(a, o, Ecto.UUID.generate(), %{}).status == 404
    assert cancel(a, o, "nonsense").status == 404
    assert ok!(hr_call(a, :get, "/hirings/#{id}", o), 200)["state"] == "open"
    assert ok!(hr_call(a, :get, "/hirings/#{id}", o), 200)["cancellation"] == nil

    view = ok!(cancel(a, o, id), 200)
    assert view["state"] == "cancelled"
    assert view["employee_id"] == nil
  end

  test "C-3: an approved hiring order blocks the cancel until it is cancelled by an order", ctx do
    %{a: a, o: o} = ctx
    cand = candidate!(a)
    id = start!(a, o)
    ok!(step(a, o, id, "application", %{"employee_id" => cand}), 200)
    k = contract!(a, cand, "approved")
    ok!(step(a, o, id, "contract"), 200)
    draft_contract = contract!(a, cand, "draft")
    order = hiring_order!(a, o, cand, k)
    ok!(hr_call(a, :post, "/orders/#{order}/approve", o), 200)

    conn = cancel(a, o, id)
    refused!(conn, "hiring_order_approved")
    assert Jason.decode!(conn.resp_body)["order_id"] == order
    assert live?(a, "hr_contract", draft_contract)
    assert ok!(hr_call(a, :get, "/hirings/#{id}", o), 200)["state"] == "open"

    cancelling =
      ok!(
        hr_call(a, :post, "/orders/#{order}/cancel", o, %{
          "order_date" => "2026-06-15",
          "reason" => "Mistake",
          "basis" => "Note"
        }),
        201
      )

    ok!(hr_call(a, :post, "/orders/#{cancelling["record_id"]}/approve", o), 200)

    assert ok!(cancel(a, o, id), 200)["state"] == "cancelled"
    refute live?(a, "hr_contract", draft_contract)
    assert live?(a, "hr_order", order)
    assert live?(a, "hr_order", cancelling["record_id"])
  end

  test "C-4: a finished hiring is not cancelled", ctx do
    %{a: a, o: o} = ctx
    cand = candidate!(a)
    id = start!(a, o)
    body = %{"employee_id" => cand, "reason" => "Referral"}
    ok!(skip(a, o, id, "application", body), 200)
    ok!(skip(a, o, id, "contract", %{"reason" => "Signed earlier"}), 200)
    order = hiring_order!(a, o, cand, contract!(a, cand, "approved"))
    ok!(hr_call(a, :post, "/orders/#{order}/approve", o), 200)
    ok!(skip(a, o, id, "deductions", %{"reason" => "None"}), 200)
    assert ok!(skip(a, o, id, "personal_sheet", %{"reason" => "Later"}), 200)["state"] == "closed"

    refused!(cancel(a, o, id), "hiring_order_approved")

    cancelling =
      ok!(
        hr_call(a, :post, "/orders/#{order}/cancel", o, %{
          "order_date" => "2026-06-15",
          "reason" => "Mistake",
          "basis" => "Note"
        }),
        201
      )

    ok!(hr_call(a, :post, "/orders/#{cancelling["record_id"]}/approve", o), 200)
    refused!(cancel(a, o, id), "hiring_not_open")
    assert ok!(hr_call(a, :get, "/hirings/#{id}", o), 200)["state"] == "closed"
  end

  # The lock is taken on a connection of its own, so the sandbox's one connection cannot fake it.
  test "P-11: binding and the probation mark wait for the card's lock", ctx do
    %{a: a, o: o} = ctx
    cand = candidate!(a)
    id = start!(a, o)

    {:ok, pg} = Repo.config() |> Keyword.drop([:pool, :pool_size]) |> Postgrex.start_link()
    key = "hr_card:" <> a.schema_name <> ":" <> cand

    for call <- [
          fn -> step(a, o, id, "application", %{"employee_id" => cand}) end,
          fn -> hr_call(a, :post, "/employees/#{cand}/probation-passed", o) end
        ] do
      Postgrex.query!(pg, "SELECT pg_advisory_lock(hashtextextended($1, 0))", [key])
      waiting = Elixir.Task.async(call)
      assert Elixir.Task.yield(waiting, 500) == nil
      Postgrex.query!(pg, "SELECT pg_advisory_unlock(hashtextextended($1, 0))", [key])
      assert {:ok, %Plug.Conn{}} = Elixir.Task.yield(waiting, 10_000)
    end
  end

  # The contract of the step 2 (T-4440, build row B9; BP-HR-32): the body of the completion IS the
  # contract, the server writes it and completes the step with it.
  test "P-12: the contract step writes the contract of the card and completes the step", ctx do
    %{a: a, o: o} = ctx
    cand = candidate!(a)
    id = start!(a, o)
    ok!(step(a, o, id, "application", %{"employee_id" => cand}), 200)

    # A step completed without a contract still needs an approved contract of the card.
    refused!(step(a, o, id, "contract"), "step_evidence_missing")
    assert contracts(a) == []

    # A broken rule writes nothing and the step stays open.
    refused!(
      step(a, o, id, "contract", contract_attrs(%{"kind" => "fixed_term"})),
      "field_invalid"
    )

    assert contracts(a) == []
    before = ok!(hr_call(a, :get, "/hirings/#{id}", o), 200)
    assert before["next_step"] == "contract"
    assert before["contract_id"] == nil

    # The body of the completion is the contract: it is written and the step moves on.
    view = ok!(step(a, o, id, "contract", contract_attrs()), 200)
    assert view["next_step"] == "hiring_order"

    assert [row] = contracts(a)
    # The hiring names the contract of its card, so the panel can approve it (T-4837).
    [contract_id] = contract_ids(a)
    assert view["contract_id"] == contract_id
    assert ok!(hr_call(a, :get, "/hirings/#{id}", o), 200)["contract_id"] == contract_id
    assert row["employee_id"] == cand
    assert row["state"] == "approved"
    assert row["salary"] == 250_000
  end

  # The other request of the same hiring finishes the step between the outer check and the card's lock: the
  # handler runs in this process, right after the lock query, before the locked body.
  test "P-14: a contract request that lost the step to another one writes nothing", ctx do
    %{a: a, o: o} = ctx
    cand = candidate!(a)
    id = start!(a, o)
    ok!(step(a, o, id, "application", %{"employee_id" => cand}), 200)

    handler = "t4440-p14-" <> id

    :ok =
      :telemetry.attach(
        handler,
        [:letflow, :repo, :query],
        fn _event, _measurements, %{query: query}, _config ->
          if query =~ "pg_advisory_lock(" do
            :telemetry.detach(handler)

            {:ok, _} =
              Letflow.Modules.Hr.Hiring.save_contract(a.schema_name, cand, contract_attrs(), o)

            ok!(step(a, o, id, "contract"), 200)
          end
        end,
        nil
      )

    on_exit(fn -> :telemetry.detach(handler) end)

    refused!(
      step(a, o, id, "contract", contract_attrs(%{"salary" => "999999"})),
      "step_not_current"
    )

    assert ok!(hr_call(a, :get, "/hirings/#{id}", o), 200)["next_step"] == "hiring_order"
    assert [%{"salary" => 250_000}] = contracts(a)
  end

  test "P-13: a contract value the record schema refuses is a 422, not a 500", ctx do
    %{a: a, o: o} = ctx
    cand = candidate!(a)
    id = start!(a, o)
    ok!(step(a, o, id, "application", %{"employee_id" => cand}), 200)

    for over <- [%{"work_place" => 5}, %{"work_place" => "a" <> <<0>>}] do
      refused!(step(a, o, id, "contract", contract_attrs(over)), "field_invalid")
      assert contracts(a) == []
      assert ok!(hr_call(a, :get, "/hirings/#{id}", o), 200)["next_step"] == "contract"
    end
  end

  test "T-5451-29: a PROCESS_OPERATOR cannot cancel a hiring through the instance route", ctx do
    %{a: a, o: o, other: other} = ctx
    id = start!(a, o)

    conn =
      conn(:post, "/#{id}/cancel")
      |> Map.put(:body_params, %{})
      |> assign(:auth_context, %{
        user_id: other,
        tenant_id: a.tenant_id,
        roles: ["PROCESS_OPERATOR"]
      })
      |> assign(:scoped_opts, prefix: a.schema_name)
      |> assign(:trace_id, "t5451-cancel")
      |> Letflow.Routers.Instances.call(Letflow.Routers.Instances.init([]))

    assert conn.status == 409, "#{conn.status} #{conn.resp_body}"
    assert ok!(hr_call(a, :get, "/hirings/#{id}", o), 200)["state"] == "open"
  end

  test "T-5451-31: the typed reasons are not stored readable outside the HR views", ctx do
    %{a: a, o: o} = ctx
    cand = candidate!(a)
    id = start!(a, o)

    body = %{"employee_id" => cand, "reason" => "Secret referral note"}
    view = ok!(skip(a, o, id, "application", body), 200)
    assert [%{"reason" => "Secret referral note"} | _] = view["steps"]

    view = ok!(cancel(a, o, id, %{"reason" => "Secret medical ground"}), 200)
    assert view["cancellation"]["reason"] == "Secret medical ground"

    projection = Repo.get!(InstanceProjection, id, prefix: a.schema_name)
    refute Jason.encode!(projection.variables) =~ "Secret referral"

    for table <- ~w(audit_entries events tasks instance_projections) do
      %{rows: [[hits]]} =
        Repo.query!(
          ~s|SELECT count(*) FROM "#{a.schema_name}"."#{table}" t WHERE t::text LIKE '%Secret %'|,
          []
        )

      assert hits == 0, "plain reason in #{table}"
    end
  end

  test "T-5451-26: a NUL byte in a card or order text is a 422, not a 500", ctx do
    %{a: a, o: o} = ctx
    cand = candidate!(a)
    nul = "a" <> <<0>>

    refused!(hr_call(a, :patch, "/employees/#{cand}", o, %{"surname" => nul}), "field_invalid")

    order = %{
      "kind" => "hiring",
      "order_date" => "2026-03-01",
      "basis" => nul,
      "employees" => [cand],
      "body" => %{}
    }

    refused!(hr_call(a, :post, "/orders", o, order), "field_invalid")
  end
end

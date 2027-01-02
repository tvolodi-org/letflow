defmodule Letflow.Modules.Hr.SignersTest do
  @moduledoc """
  T-4408 (HR slice H1, build task B5; design `docs/bp/hr/h1-module-shell.md` 4.1, 4.4, 5): the
  Company signer with a date range, through the two `:HrAccess` routes and `signer_on/3`.

  Tests: S-1 the period is written open and read back; S-2 a second signer from a later date
  closes the open period the day before, in one write; S-2b a deputy is added with an end date and
  closes nothing; S-3 an overlapping date and a date before
  the open period are refused 422 and nothing is written; S-4 the field refusals write nothing;
  S-5 `signer_on/3` answers the signer of a date and none for a date without one; S-6 no
  `:HrAccess` is 403 and another tenant never sees the periods (INV-10); S-7 the audit lines
  carry the field names, never the values.

  `async: false`: tenant provisioning switches the sandbox to `:auto`. Invented people only
  (D-261).
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Audit
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.OrderPrint
  alias Letflow.Modules.Hr.Orders
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Hr.SignatureOrders
  alias Letflow.Modules.Hr.Signers
  alias Letflow.Modules.Org
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4408-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4408-b")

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
    grant!(a.schema_name, :TASK_WORKER, ["HrAccess"])

    company = company!(a.schema_name, "C-A", "123456789012")
    other_company = company!(b.schema_name, "C-B", "123456789013")

    {:ok, a: a, b: b, officer: officer, company: company, other_company: other_company}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4408 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4408-install-trace")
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

  # The tenant administrator grants a role its permissions (T-4555: the normal model).
  defp grant!(schema, role, permissions) do
    {:ok, _} =
      Letflow.Api.TenantGrants.put_role(schema, role, permissions, %{
        user_id: Ecto.UUID.generate(),
        credential: "test",
        trace_id: "t4408-grant-trace"
      })
  end

  defp company!(schema, code, bin) do
    {:ok, company} =
      Org.create_legal_entity(
        schema,
        %{"code" => code, "name" => "Company #{code}", "bin" => bin},
        %{actor_id: Ecto.UUID.generate(), idempotency_key: "t4408-company-#{code}"}
      )

    company
  end

  defp hr(t, method, path, roles, body \\ %{}, user_id \\ Ecto.UUID.generate()) do
    conn(method, path)
    |> Map.put(:body_params, if(method == :get, do: %{}, else: body))
    |> Map.put(:query_string, if(method == :get, do: URI.encode_query(body), else: ""))
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4408-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp as_officer(ctx, method, path, body \\ %{}),
    do: hr(ctx.a, method, path, ["TASK_WORKER"], body, ctx.officer.id)

  defp json(conn), do: Letflow.ModuleConnCase.json(conn)

  defp reason(conn), do: Jason.decode!(conn.resp_body)["reason"]

  defp signer(ctx, extra \\ %{}) do
    Map.merge(
      %{
        "legal_entity_id" => ctx.company["record_id"],
        "name" => "Invented Director",
        "title" => "Director",
        "valid_from" => "2026-01-01"
      },
      extra
    )
  end

  defp count(t, type),
    do:
      Repo.aggregate(from(l in Latest, where: l.entity_type == ^type), :count,
        prefix: t.schema_name
      )

  test "S-1: the period is written open and read back", ctx do
    conn = as_officer(ctx, :post, "/signers", signer(ctx))
    assert conn.status == 201, conn.resp_body
    period = json(conn)
    assert period["legal_entity_id"] == ctx.company["record_id"]
    assert period["name"] == "Invented Director"
    assert period["title"] == "Director"
    assert period["valid_from"] == "2026-01-01"
    refute Map.has_key?(period, "valid_to")
    assert count(ctx.a, "hr_company_signer") == 1

    listed = json(as_officer(ctx, :get, "/signers"))
    assert length(listed["items"]) == 1
    assert hd(listed["items"])["record_id"] == period["record_id"]

    # the shape of the answer is the fields of the period and the record id, as the card and the
    # order answers carry (the type is not part of it)
    refute Map.has_key?(period, "entity_type")
    refute Map.has_key?(hd(listed["items"]), "entity_type")

    filtered =
      json(as_officer(ctx, :get, "/signers", %{"legal_entity_id" => ctx.company["record_id"]}))

    assert length(filtered["items"]) == 1

    assert json(as_officer(ctx, :get, "/signers", %{"legal_entity_id" => Ecto.UUID.generate()}))[
             "items"
           ] == []

    assert as_officer(ctx, :get, "/signers", %{"legal_entity_id" => "nope"}).status == 422
  end

  test "S-2: a second signer from a later date closes the open period the day before", ctx do
    first = json(as_officer(ctx, :post, "/signers", signer(ctx)))

    second =
      json(as_officer(ctx, :post, "/signers", signer(ctx, %{"valid_from" => "2026-06-01"})))

    assert second["valid_from"] == "2026-06-01"
    assert count(ctx.a, "hr_company_signer") == 2

    periods = json(as_officer(ctx, :get, "/signers"))["items"]
    assert length(periods) == 2

    closed = Enum.find(periods, &(&1["record_id"] == first["record_id"]))
    assert closed["valid_to"] == "2026-05-31"

    open = Enum.find(periods, &(&1["record_id"] == second["record_id"]))
    refute Map.has_key?(open, "valid_to")
  end

  test "S-2b: a deputy with a power of attorney is added with an end and closes nothing", ctx do
    director = json(as_officer(ctx, :post, "/signers", signer(ctx)))

    conn =
      as_officer(
        ctx,
        :post,
        "/signers",
        signer(ctx, %{
          "name" => "Invented Deputy",
          "basis" => "power_of_attorney",
          "main" => false,
          "valid_from" => "2026-03-01",
          "valid_to" => "2026-09-30"
        })
      )

    assert conn.status == 201, conn.resp_body
    assert json(conn)["valid_to"] == "2026-09-30"

    periods = json(as_officer(ctx, :get, "/signers"))["items"]
    assert length(periods) == 2

    open = Enum.find(periods, &(&1["record_id"] == director["record_id"]))
    refute Map.has_key?(open, "valid_to")
  end

  test "S-3: an overlapping date and a date before the open period write nothing", ctx do
    assert as_officer(ctx, :post, "/signers", signer(ctx)).status == 201

    assert as_officer(ctx, :post, "/signers", signer(ctx, %{"valid_from" => "2026-06-01"})).status ==
             201

    for date <- ["2026-06-01", "2026-03-01", "2025-01-01"] do
      conn = as_officer(ctx, :post, "/signers", signer(ctx, %{"valid_from" => date}))
      assert conn.status == 422, date
      assert reason(conn) == "signer_period_overlap", date
    end

    assert count(ctx.a, "hr_company_signer") == 2
  end

  test "S-4: the field refusals write nothing", ctx do
    for extra <- [
          %{"name" => ""},
          %{"title" => nil},
          %{"valid_from" => "not-a-date"},
          %{"valid_from" => "2026-1-1"},
          %{"name" => String.duplicate("x", 201)},
          %{"unknown_key" => "x"},
          # T-5366: a new period may carry its end; an end before its start stays refused
          %{"valid_to" => "2025-12-31"}
        ] do
      assert as_officer(ctx, :post, "/signers", signer(ctx, extra)).status == 422, inspect(extra)
    end

    assert as_officer(ctx, :post, "/signers", signer(ctx, %{"legal_entity_id" => "nope"})).status ==
             422

    assert as_officer(ctx, :post, "/signers", signer(ctx, %{"legal_entity_id" => nil})).status ==
             422

    assert count(ctx.a, "hr_company_signer") == 0
  end

  test "S-4x: an x_ key of the body is dropped, not refused (REQ-550 slice I3)", ctx do
    # Design `docs/design/x-values-on-module-managed-types.md` section 5.3: a module route that
    # takes a record document drops an `x_` key of the body. `hr_company_signer` is an
    # EXTENSIBLE type (the hr module closes every type but this one).
    conn = as_officer(ctx, :post, "/signers", signer(ctx, %{"x_note" => "attempt"}))
    assert conn.status == 201, conn.resp_body
    period = json(conn)
    assert period["name"] == "Invented Director"
    refute Map.has_key?(period, "x_note")

    conn = as_officer(ctx, :patch, "/signers/#{period["record_id"]}", change_body(%{"x_note" => "attempt"}))
    assert conn.status == 200, conn.resp_body
    assert json(conn)["name"] == "Corrected Director"
  end

  test "S-5: signer_on/3 answers the signer of a date and none for a date without one", ctx do
    assert as_officer(ctx, :post, "/signers", signer(ctx)).status == 201

    assert as_officer(ctx, :post, "/signers", signer(ctx, %{"valid_from" => "2026-06-01"})).status ==
             201

    company = ctx.company["record_id"]

    assert {:ok, first} = Signers.signer_on(ctx.a.schema_name, company, ~D[2026-03-01])
    assert first["valid_from"] == "2026-01-01"
    assert first["valid_to"] == "2026-05-31"

    assert {:ok, second} = Signers.signer_on(ctx.a.schema_name, company, ~D[2026-07-01])
    assert second["valid_from"] == "2026-06-01"

    assert {:error, :not_found} = Signers.signer_on(ctx.a.schema_name, company, ~D[2025-12-31])

    assert {:error, {:field_invalid, "date"}} =
             Signers.signer_on(ctx.a.schema_name, company, "not-a-date")

    assert {:error, :not_found} =
             Signers.signer_on(ctx.a.schema_name, Ecto.UUID.generate(), ~D[2026-03-01])

    # another tenant never reads the signer of this one (INV-10)
    assert {:error, :not_found} =
             Signers.signer_on(ctx.b.schema_name, company, ~D[2026-03-01])
  end

  test "S-6: no HrAccess is 403 and another tenant never sees the periods (INV-10)", ctx do
    assert as_officer(ctx, :post, "/signers", signer(ctx)).status == 201

    for roles <- [[], ["TENANT_ADMIN"], ["TENANT_AUDITOR"]] do
      assert hr(ctx.a, :get, "/signers", roles).status == 403, inspect(roles)
      assert hr(ctx.a, :post, "/signers", roles, signer(ctx)).status == 403, inspect(roles)
    end

    other = user!(ctx.b.schema_name)
    grant!(ctx.b.schema_name, :TASK_WORKER, ["HrAccess"])

    assert json(hr(ctx.b, :get, "/signers", ["TASK_WORKER"], %{}, other.id))["items"] == []

    assert hr(ctx.b, :post, "/signers", ["TASK_WORKER"], signer(ctx), other.id).status == 404
    assert count(ctx.a, "hr_company_signer") == 1
    assert count(ctx.b, "hr_company_signer") == 0
  end

  test "S-7: the audit lines carry the field names, never the values", ctx do
    assert as_officer(ctx, :post, "/signers", signer(ctx)).status == 201

    assert as_officer(ctx, :post, "/signers", signer(ctx, %{"valid_from" => "2026-06-01"})).status ==
             201

    {:ok, %{items: items}} =
      Audit.list_entries(%{
        prefix: ctx.a.schema_name,
        page_size: 100,
        resource_type: "hr_company_signer"
      })

    actions = Enum.map(items, & &1.action)
    assert "hr_company_signer.created" in actions
    assert "hr_company_signer.closed" in actions
    refute inspect(items) =~ "Invented Director"
  end

  # -- the change of a period (REQ-948, T-5311) -----------------------------------------------------

  # The card of an employee of a unit of the company: the company of an order is the legal entity of
  # the unit of its employee (the way the print finds it).
  defp card_of_company!(schema, company_id) do
    n = System.unique_integer([:positive])
    o = fn -> %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()} end

    {:ok, site} =
      Org.create_site(
        schema,
        %{"code" => "S#{n}", "name" => "Site", "legal_entity_id" => company_id},
        o.()
      )

    {:ok, unit} =
      Org.create_unit(
        schema,
        %{
          "code" => "U#{n}",
          "name" => "Unit",
          "legal_entity_id" => company_id,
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

    attrs = %{
      entity_type: "hr_employee_card",
      field_values: %{
        "org_employee_id" => emp["record_id"],
        "surname" => "Testov#{n}",
        "name" => "Aman",
        "gender" => "male",
        "status" => "working"
      },
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: the invented card of the employee of the company)
    {:ok, %{record: r}} = Records.create_record(attrs, schema, ManagedTypes.owner_for!(Hr))
    r.record_id
  end

  # A bonus draft of the company on a date.
  defp order!(ctx, card_id, date) do
    body = %{
      "kind" => "bonus",
      "order_date" => date,
      "basis" => "Quarter results",
      "employees" => [card_id],
      "body" => %{
        "reason" => "Quarter results",
        "lines" => [%{"employee_id" => card_id, "amount" => "150000.50"}]
      }
    }

    conn = as_officer(ctx, :post, "/orders", body)
    assert conn.status == 201, conn.resp_body
    json(conn)["record_id"]
  end

  # The state of an order (the guard of the change of a period is by state).
  defp state!(ctx, id, state) do
    {:ok, rec} = Letflow.Modules.ReadApi.lookup(ctx.a.schema_name, id, ["hr_order"])
    fv = rec |> Map.drop(["record_id", "entity_type"]) |> Map.put("state", state)

    attrs = %{
      entity_type: "hr_order",
      record_id: id,
      field_values: fv,
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: the state of the order)
    {:ok, _} = Records.update_record(attrs, ctx.a.schema_name, ManagedTypes.owner_for!(Hr))
  end

  # An approved order of the company (it has a number, so the print of it carries the signer).
  defp approved_order!(ctx, card_id, date) do
    id = order!(ctx, card_id, date)
    conn = as_officer(ctx, :post, "/orders/#{id}/approve", %{"decision" => "approve"})
    assert conn.status == 200, conn.resp_body
    id
  end

  defp change_body(extra \\ %{}) do
    Map.merge(
      %{"name" => "Corrected Director", "title" => "Chief Director", "valid_to" => "2026-12-31"},
      extra
    )
  end

  # A period that already has an end: the route adds an OPEN period only, so the fixture writes the
  # closed one the way the module writes it (the fields of the type, the company of the test).
  defp closed_period!(ctx, valid_to) do
    attrs = %{
      entity_type: "hr_company_signer",
      field_values: %{
        "legal_entity_id" => ctx.company["record_id"],
        "name" => "Invented Director",
        "title" => "Director",
        "valid_from" => "2026-01-01",
        "valid_to" => valid_to
      },
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: the invented closed period of the company)
    {:ok, %{record: r}} =
      Records.create_record(attrs, ctx.a.schema_name, ManagedTypes.owner_for!(Hr))

    r.record_id
  end

  defp audit_lines(ctx) do
    {:ok, %{items: items}} =
      Audit.list_entries(%{
        prefix: ctx.a.schema_name,
        page_size: 100,
        resource_type: "hr_company_signer"
      })

    Enum.filter(items, &(&1.action == "hr_company_signer.updated"))
  end

  test "C-1: the change of a period answers the changed period", ctx do
    period = json(as_officer(ctx, :post, "/signers", signer(ctx)))
    id = period["record_id"]

    conn = as_officer(ctx, :patch, "/signers/#{id}", change_body())
    assert conn.status == 200, conn.resp_body
    changed = json(conn)

    assert changed["record_id"] == id
    assert changed["legal_entity_id"] == ctx.company["record_id"]
    assert changed["name"] == "Corrected Director"
    assert changed["title"] == "Chief Director"
    assert changed["valid_from"] == "2026-01-01"
    assert changed["valid_to"] == "2026-12-31"
    refute Map.has_key?(changed, "entity_type")

    # the list of the periods shows the changed period
    listed = json(as_officer(ctx, :get, "/signers"))["items"]
    assert Enum.find(listed, &(&1["record_id"] == id))["name"] == "Corrected Director"

    # the routes of today keep their behaviour: the add from a date after the changed period
    assert as_officer(ctx, :get, "/signers").status == 200

    assert as_officer(ctx, :post, "/signers", signer(ctx, %{"valid_from" => "2027-01-01"})).status ==
             201
  end

  test "C-2: only the name, the title and the end of the period change", ctx do
    period = json(as_officer(ctx, :post, "/signers", signer(ctx)))
    id = period["record_id"]

    for key <- ["legal_entity_id", "valid_from", "record_id", "unknown_key"] do
      conn = as_officer(ctx, :patch, "/signers/#{id}", Map.put(change_body(), key, "x"))
      assert conn.status == 422, key
      assert reason(conn) == "field_not_allowed", key
      assert json(conn)["field"] == key, key
    end

    for body <- [
          change_body(%{"name" => ""}),
          change_body(%{"title" => nil}),
          change_body(%{"name" => String.duplicate("x", 201)}),
          change_body(%{"valid_to" => "not-a-date"}),
          change_body(%{"valid_to" => "2026-1-1"}),
          change_body(%{"valid_to" => "2025-12-31"})
        ] do
      conn = as_officer(ctx, :patch, "/signers/#{id}", body)
      assert conn.status == 422, inspect(body)
      assert reason(conn) == "field_invalid", inspect(body)
    end

    # the period keeps its fields and no audit line is written
    listed = json(as_officer(ctx, :get, "/signers"))["items"]
    kept = Enum.find(listed, &(&1["record_id"] == id))
    assert kept["name"] == "Invented Director"
    assert kept["title"] == "Director"
    refute Map.has_key?(kept, "valid_to")
    assert audit_lines(ctx) == []
  end

  test "C-3: an end of the period that overlaps another period is refused", ctx do
    first = json(as_officer(ctx, :post, "/signers", signer(ctx)))

    _second =
      json(as_officer(ctx, :post, "/signers", signer(ctx, %{"valid_from" => "2026-06-01"})))

    # the first period is closed on the first day of the second one: the ranges would overlap
    conn =
      as_officer(
        ctx,
        :patch,
        "/signers/#{first["record_id"]}",
        change_body(%{"valid_to" => "2026-06-01"})
      )

    assert conn.status == 422
    assert reason(conn) == "signer_period_overlap"

    # the first period is opened again while the second one is open: the company would keep two
    # open periods, so the change is refused as well
    conn =
      as_officer(
        ctx,
        :patch,
        "/signers/#{first["record_id"]}",
        change_body(%{"valid_to" => ""})
      )

    assert conn.status == 422
    assert reason(conn) == "signer_period_overlap"

    assert audit_lines(ctx) == []
  end

  test "C-4: a period that an order of the company names is not changed", ctx do
    period = json(as_officer(ctx, :post, "/signers", signer(ctx)))
    id = period["record_id"]
    card = card_of_company!(ctx.a.schema_name, ctx.company["record_id"])

    # (a) an order in the state approved whose date falls inside the period: closing the period
    # before that date would change the signer of the order
    order = approved_order!(ctx, card, "2026-03-10")

    conn = as_officer(ctx, :patch, "/signers/#{id}", change_body(%{"valid_to" => "2026-02-01"}))
    assert conn.status == 422
    assert reason(conn) == "signer_period_in_use"

    listed = json(as_officer(ctx, :get, "/signers"))["items"]
    kept = Enum.find(listed, &(&1["record_id"] == id))
    refute Map.has_key?(kept, "valid_to")
    assert audit_lines(ctx) == []

    # (b) the same order in the state draft: the same close answers 200
    state!(ctx, order, "draft")

    conn = as_officer(ctx, :patch, "/signers/#{id}", change_body(%{"valid_to" => "2026-02-01"}))
    assert conn.status == 200, conn.resp_body
    assert json(conn)["valid_to"] == "2026-02-01"
    assert length(audit_lines(ctx)) == 1

    # and in the state cancelled: the close answers 200 as well
    state!(ctx, order, "cancelled")

    conn = as_officer(ctx, :patch, "/signers/#{id}", change_body(%{"valid_to" => "2026-03-01"}))
    assert conn.status == 200, conn.resp_body
    assert length(audit_lines(ctx)) == 2

    # and in the state closed: an order that is closed is on paper, so it blocks like the state
    # approved (criterion 3 names the states approved, printed and closed as the ones that block)
    closed_order = approved_order!(ctx, card, "2026-02-10")
    state!(ctx, closed_order, "closed")

    conn = as_officer(ctx, :patch, "/signers/#{id}", change_body(%{"valid_to" => "2026-01-15"}))
    assert conn.status == 422
    assert reason(conn) == "signer_period_in_use"

    # nothing is written by the refusal: the period keeps its end and no audit line is written
    listed = json(as_officer(ctx, :get, "/signers"))["items"]
    assert Enum.find(listed, &(&1["record_id"] == id))["valid_to"] == "2026-03-01"
    assert length(audit_lines(ctx)) == 2
  end

  test "C-5: the name of a period that an order of the company names is not corrected", ctx do
    period = json(as_officer(ctx, :post, "/signers", signer(ctx)))
    id = period["record_id"]
    card = card_of_company!(ctx.a.schema_name, ctx.company["record_id"])

    # (c) an order in the state printed whose date falls inside the period
    order = approved_order!(ctx, card, "2026-03-10")
    state!(ctx, order, "printed")

    conn = as_officer(ctx, :patch, "/signers/#{id}", change_body(%{"title" => "Chief Director"}))
    assert conn.status == 422
    assert reason(conn) == "signer_period_in_use"

    listed = json(as_officer(ctx, :get, "/signers"))["items"]
    assert Enum.find(listed, &(&1["record_id"] == id))["title"] == "Director"
    assert audit_lines(ctx) == []

    # the print of that order still carries the old name and the old title (the paper and the
    # reprint are the same)
    {:ok, order_map} = Orders.get(ctx.a.schema_name, order)
    {:ok, _form, data} = OrderPrint.data(ctx.a.schema_name, order_map, "ru")
    assert data["signer"] == "Invented Director"
    assert data["signer_position"] == "Director"

    # (d) an order in the state approved that was NOT printed: the state does not say whether the
    # order is on paper, so the name is not corrected either
    other = approved_order!(ctx, card, "2026-03-11")

    conn = as_officer(ctx, :patch, "/signers/#{id}", change_body(%{"title" => "Chief Director"}))
    assert conn.status == 422
    assert reason(conn) == "signer_period_in_use"
    assert audit_lines(ctx) == []

    # (e) an order in the state approved that WAS printed through the director's print: the print
    # leaves the state as it is, and the reprint still carries the old name and the old title
    {:ok, _form, _data, _order} = SignatureOrders.print(ctx.a.schema_name, other, "ru")

    conn = as_officer(ctx, :patch, "/signers/#{id}", change_body(%{"title" => "Chief Director"}))
    assert conn.status == 422
    assert reason(conn) == "signer_period_in_use"
    assert audit_lines(ctx) == []

    {:ok, _form, data, _order} = SignatureOrders.print(ctx.a.schema_name, other, "ru")
    assert data["signer"] == "Invented Director"
    assert data["signer_position"] == "Director"
  end

  test "C-6: the audit of the change names the fields that changed, never their values", ctx do
    period = json(as_officer(ctx, :post, "/signers", signer(ctx)))
    id = period["record_id"]

    conn = as_officer(ctx, :patch, "/signers/#{id}", change_body())
    assert conn.status == 200, conn.resp_body

    assert [line] = audit_lines(ctx)
    assert line.resource_type == "hr_company_signer"
    assert line.resource_id == id
    assert line.after_state == %{"fields" => ["name", "title", "valid_to"]}
    refute inspect(line) =~ "Corrected Director"
  end

  test "C-7: the change needs the HR permission and the period of this tenant", ctx do
    period = json(as_officer(ctx, :post, "/signers", signer(ctx)))
    id = period["record_id"]
    body = change_body()

    for roles <- [[], ["TENANT_ADMIN"], ["TENANT_AUDITOR"]] do
      assert hr(ctx.a, :patch, "/signers/#{id}", roles, body).status == 403, inspect(roles)
    end

    # an id that is not a period of this tenant is the same 404 as an unknown one (INV-5)
    assert as_officer(ctx, :patch, "/signers/#{Ecto.UUID.generate()}", body).status == 404
    assert as_officer(ctx, :patch, "/signers/nope", body).status == 404

    # the period of another tenant is not changed
    other = user!(ctx.b.schema_name)
    grant!(ctx.b.schema_name, :TASK_WORKER, ["HrAccess"])

    assert hr(ctx.b, :patch, "/signers/#{id}", ["TASK_WORKER"], body, other.id).status == 404

    listed = json(as_officer(ctx, :get, "/signers"))["items"]
    assert Enum.find(listed, &(&1["record_id"] == id))["name"] == "Invented Director"
    assert audit_lines(ctx) == []
  end

  test "C-8: a change of one field names that field alone", ctx do
    period = json(as_officer(ctx, :post, "/signers", signer(ctx)))
    id = period["record_id"]

    # only the title changes: the line names the title and nothing else
    conn =
      as_officer(
        ctx,
        :patch,
        "/signers/#{id}",
        %{"name" => "Invented Director", "title" => "Chief Director", "valid_to" => ""}
      )

    assert conn.status == 200, conn.resp_body
    assert json(conn)["title"] == "Chief Director"

    assert [line] = audit_lines(ctx)
    assert line.after_state == %{"fields" => ["title"]}
  end

  test "C-9: an empty end opens the period again, and an order in the state executed does not block",
       ctx do
    period = json(as_officer(ctx, :post, "/signers", signer(ctx)))
    id = period["record_id"]

    kept = %{"name" => "Invented Director", "title" => "Director"}

    # the period is closed at a date
    conn =
      as_officer(ctx, :patch, "/signers/#{id}", Map.put(kept, "valid_to", "2026-12-31"))

    assert conn.status == 200, conn.resp_body
    assert json(conn)["valid_to"] == "2026-12-31"

    # an empty end opens it again: the period carries no end at all
    conn = as_officer(ctx, :patch, "/signers/#{id}", Map.put(kept, "valid_to", ""))

    assert conn.status == 200, conn.resp_body
    refute Map.has_key?(json(conn), "valid_to")

    listed = json(as_officer(ctx, :get, "/signers"))["items"]
    refute Map.has_key?(Enum.find(listed, &(&1["record_id"] == id)), "valid_to")

    # an order in the state executed does NOT block: it has no number yet and it is on its way to
    # the approval, so a close that would change its signer is answered 200
    card = card_of_company!(ctx.a.schema_name, ctx.company["record_id"])
    order = order!(ctx, card, "2026-03-10")
    state!(ctx, order, "executed")

    conn =
      as_officer(ctx, :patch, "/signers/#{id}", Map.put(kept, "valid_to", "2026-02-01"))

    assert conn.status == 200, conn.resp_body
    assert json(conn)["valid_to"] == "2026-02-01"
  end

  test "C-10: an extension of a closed period over the date of an order of the company is refused",
       ctx do
    # the period has an end (2026-03-31), so the order below carries a date AFTER it: the order
    # has no signer today, and the extension would give it one
    id = closed_period!(ctx, "2026-03-31")
    card = card_of_company!(ctx.a.schema_name, ctx.company["record_id"])
    order = approved_order!(ctx, card, "2026-06-15")

    conn = as_officer(ctx, :patch, "/signers/#{id}", change_body(%{"valid_to" => "2026-12-31"}))
    assert conn.status == 422
    assert reason(conn) == "signer_period_in_use"

    # nothing is written: the period keeps its fields and no audit line is written
    listed = json(as_officer(ctx, :get, "/signers"))["items"]
    kept = Enum.find(listed, &(&1["record_id"] == id))
    assert kept["valid_to"] == "2026-03-31"
    assert kept["name"] == "Invented Director"
    assert kept["title"] == "Director"
    assert audit_lines(ctx) == []

    # the order keeps its own state: it is the order of the company that blocks the extension
    {:ok, order_map} = Orders.get(ctx.a.schema_name, order)
    assert order_map["state"] == "approved"
  end
end

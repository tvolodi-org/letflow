defmodule Letflow.Modules.Hr.PrintFallbackTest do
  @moduledoc """
  T-5156 (REQ-943 part 4, SR-22): the eight tenant print routes of the HR router answer the two
  layout headers, pass the caller to the print and no longer refuse an outdated own copy with 422.

  H1..H8 one case per route: an outdated copy gives 200, the standard layout, the headers
  `standard-fallback`/`outdated` and one audit row with the caller per template and day; a usable
  copy is `own`/`usable`, none is `standard`/`none`. H9 the order print still moves the order to
  `printed` on a fallback. H10 the copy of company A never changes the answer of company B (D-170).
  H11 the permission of every route is unchanged. H12 the two timesheet routes carry no header.
  The scanner-down answer (500, no bytes) is not tested here: the router has no production seam to
  fake the scanner. `async: false` (tenant provisioning). Invented people only.
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Letflow.DocumentSqlFixture, only: [exec!: 2, table: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.TenantGrants
  alias Letflow.CompanyTemplateFixture, as: C
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Documents.PdfConverter
  alias Letflow.Documents.PrintHeaders
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Records
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.PdfConverterStandIn, as: StandIn
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @moduletag timeout: 300_000

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])
  @fallback "document.official_form_template_fallback"

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t5156-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t5156-b")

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

    # T-4555: the HR permissions are granted to ROLES. The Chief HR Officer holds the role with the
    # HR access, the director the role with the right to read the orders waiting for signature.
    officer = user!(a.schema_name)
    grant!(a.schema_name, :TASK_WORKER, ["HrAccess"], officer.id)
    officer_b = user!(b.schema_name)
    grant!(b.schema_name, :TASK_WORKER, ["HrAccess"], officer_b.id)

    director = user!(a.schema_name).id
    grant!(a.schema_name, :PROCESS_OPERATOR, ["HrOrdersSignRead"], director)

    holds_role!(officer.id, ["TASK_WORKER"])
    holds_role!(officer_b.id, ["TASK_WORKER"])
    holds_role!(director, ["PROCESS_OPERATOR"])

    {:ok, a: a, b: b, o: officer.id, ob: officer_b.id, director: director}
  end

  defp grant!(schema, role, permissions, actor_id) do
    {:ok, _} = TenantGrants.put_role(schema, role, permissions, %{user_id: actor_id})
  end

  # A caller with no grant is a tenant administrator: the HR permission is in no catch-all.
  # `:persistent_term`, not the process dictionary: a route can be called from a `Task`.
  defp holds_role!(user_id, roles) do
    :persistent_term.put({__MODULE__, user_id}, roles)
    on_exit(fn -> :persistent_term.erase({__MODULE__, user_id}) end)
  end

  defp roles_of(user_id), do: :persistent_term.get({__MODULE__, user_id}, ["TENANT_ADMIN"])

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4437 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t5156-install-trace")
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

  # The org structure of the card: the company (the legal entity), the unit, the position and the
  # employee the card points at. The BIN of a company is unique in the tenant, so it carries the
  # number of the structure.
  defp org!(schema) do
    n = System.unique_integer([:positive])
    o = fn -> %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()} end
    bin = String.pad_leading("#{n}", 12, "1")

    {:ok, company} =
      Org.create_legal_entity(
        schema,
        %{"code" => "LE#{n}", "name" => "Company #{n}", "bin" => bin},
        o.()
      )

    {:ok, site} =
      Org.create_site(
        schema,
        %{"code" => "S#{n}", "name" => "Site #{n}", "legal_entity_id" => company["record_id"]},
        o.()
      )

    {:ok, unit} =
      Org.create_unit(
        schema,
        %{
          "code" => "U#{n}",
          "name" => "Unit #{n}",
          "legal_entity_id" => company["record_id"],
          "site_id" => site["record_id"]
        },
        o.()
      )

    {:ok, position} =
      Org.create_position(
        schema,
        %{"code" => "P#{n}", "name" => "Engineer #{n}", "org_unit_id" => unit["record_id"]},
        o.()
      )

    {:ok, employee} =
      Org.create_employee(
        schema,
        %{
          "code" => "E#{n}",
          "full_name" => "Invented Person #{n}",
          "org_unit_id" => unit["record_id"],
          "position_id" => position["record_id"]
        },
        o.()
      )

    %{
      company: company,
      unit: unit,
      position: position,
      employee: employee["record_id"],
      employee_code: employee["code"]
    }
  end

  # An invented card of the tenant (the generic routes refuse the managed type).
  defp card!(schema, org, gender, extra \\ %{}) do
    fv =
      Map.merge(
        %{
          "org_employee_id" => org.employee,
          "surname" => "Testov",
          "name" => "Aman",
          "patronymic" => "Qyzmet",
          "gender" => gender,
          "iin" => "123456789012",
          "status" => "candidate"
        },
        extra
      )

    put!(schema, "hr_employee_card", fv)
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

  # The Company signer of the company (the printed forms carry its name and title).
  defp signer!(ctx, org) do
    conn =
      hr_call(ctx.a, :post, "/signers", ctx.o, %{
        "legal_entity_id" => org.company["record_id"],
        "name" => "Invented Director",
        "title" => "Director",
        "valid_from" => "2026-01-01"
      })

    assert conn.status == 201, conn.resp_body
    :ok
  end

  # An approved contract of the card (step 2) and the hiring order that cites it (step 3).
  defp approved_hiring!(ctx, card, org, salary \\ 150_000) do
    contract =
      put!(ctx.a.schema_name, "hr_contract", %{
        "employee_id" => card,
        "contract_date" => "2026-03-01",
        "kind" => "open_ended",
        "start_date" => "2026-03-15",
        "position_id" => org.position["record_id"],
        "unit_id" => org.unit["record_id"],
        "salary" => salary,
        "probation_months" => 3,
        "probation_from" => "2026-03-15",
        "probation_to" => "2026-06-15",
        "state" => "approved"
      })

    conn =
      hr_call(ctx.a, :post, "/orders", ctx.o, %{
        "kind" => "hiring",
        "order_date" => "2026-03-10",
        "place" => "Almaty",
        "title" => "Hiring",
        "legal_basis" => "Labour Code",
        "basis" => "Labour contract",
        "employees" => [card],
        "body" => %{"contract_id" => contract}
      })

    assert conn.status == 201, conn.resp_body
    id = body_of(conn)["record_id"]

    approved = hr_call(ctx.a, :post, "/orders/#{id}/approve", ctx.o)
    assert approved.status == 200, approved.resp_body
    id
  end

  defp hr_call(t, method, path, user_id, body \\ %{}, query \\ %{}) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> Map.put(:query_params, query)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles_of(user_id)})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t5156-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  # The text of a printed `.docx`: the runs of `word/document.xml` as one string.
  defp docx_text(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {name, _} -> name == ~c"word/document.xml" end)
    String.replace(xml, ~r/<[^>]*>/, " ")
  end

  defp header(conn, name), do: conn |> get_resp_header(name) |> List.first()

  defp assert_marks(conn, layout, own) do
    assert conn.status == 200, conn.resp_body
    assert header(conn, PrintHeaders.layout_header()) == layout
    assert header(conn, PrintHeaders.own_header()) == own
  end

  # The fallback rows of the tenant: the actor of the print and the copy it fell back from.
  defp fallback_rows(t) do
    %{rows: rows} =
      exec!(
        "SELECT actor_id::text FROM #{table(t.schema_name, "audit_entries")} WHERE action = $1 ORDER BY timestamp, id",
        [@fallback]
      )

    Enum.map(rows, fn [actor] -> actor end)
  end

  # One route, three states of the copy of `form` (lang ru): none, outdated, usable. `call` is
  # `fn -> conn end`; `same_bytes?` is false for a route whose bytes carry a state of their own.
  defp walk!(ctx, form, caller, call, same_bytes? \\ true) do
    %{a: a} = ctx
    none = call.()
    assert_marks(none, "standard", "none")
    assert fallback_rows(a) == []

    C.outdated!(a.schema_name, a.tenant_id, form, "default")
    fallen = call.()
    assert_marks(fallen, "standard-fallback", "outdated")
    refute docx_text(fallen.resp_body) =~ C.marker()
    if same_bytes?, do: assert(fallen.resp_body == none.resp_body)
    assert fallback_rows(a) == [caller]

    # a second print on the same day adds no row
    assert_marks(call.(), "standard-fallback", "outdated")
    assert fallback_rows(a) == [caller]

    # an own copy that passes (the language of the request) is printed and says so
    C.active!(a.schema_name, form, "ru")
    usable = call.()
    assert_marks(usable, "own", "usable")
    assert docx_text(usable.resp_body) =~ C.marker()
  end

  @docx %{"format" => "docx", "lang" => "ru"}

  test "H1 GET /employees/print-empty", %{o: o} = ctx do
    walk!(ctx, "hr_app_hire", o, fn ->
      hr_call(
        ctx.a,
        :get,
        "/employees/print-empty",
        o,
        %{},
        Map.put(@docx, "form", "hr_app_hire")
      )
    end)
  end

  test "H2 GET /employees/:id/print", %{a: a, o: o} = ctx do
    org = org!(a.schema_name)
    card = card!(a.schema_name, org, "male")

    walk!(ctx, "hr_tax_ded", o, fn ->
      hr_call(a, :get, "/employees/#{card}/print", o, %{}, Map.put(@docx, "form", "hr_tax_ded"))
    end)
  end

  test "H3 GET /orders/print-empty", %{a: a, o: o} = ctx do
    walk!(ctx, "hr_order_hire", o, fn ->
      hr_call(a, :get, "/orders/print-empty", o, %{}, Map.put(@docx, "kind", "hiring"))
    end)
  end

  test "H4 GET /orders/print-register", %{a: a, o: o} = ctx do
    walk!(ctx, "hr_order_register", o, fn ->
      hr_call(a, :get, "/orders/print-register", o, %{}, Map.put(@docx, "series", "k"))
    end)
  end

  test "H5 POST /orders/:id/print and H9 the order becomes printed on a fallback", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org, "male")
    id = approved_hiring!(ctx, card, org)

    walk!(
      ctx,
      "hr_order_hire",
      o,
      fn -> hr_call(a, :post, "/orders/#{id}/print", o, %{}, @docx) end,
      false
    )

    {:ok, order} = Hr.Orders.get(a.schema_name, id)
    assert order["state"] == "printed"
  end

  test "H9 a first print on a fallback moves the approved order to printed", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org, "male")
    id = approved_hiring!(ctx, card, org)
    C.outdated!(a.schema_name, a.tenant_id, "hr_order_hire", "default")
    assert {:ok, %{"state" => "approved"}} = Hr.Orders.get(a.schema_name, id)

    assert_marks(
      hr_call(a, :post, "/orders/#{id}/print", o, %{}, @docx),
      "standard-fallback",
      "outdated"
    )

    assert {:ok, %{"state" => "printed"}} = Hr.Orders.get(a.schema_name, id)
  end

  test "H6 POST /orders-for-signature/:id/print (the director, the audit names the director)",
       ctx do
    %{a: a, o: o, director: d} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org, "male")
    id = approved_hiring!(ctx, card, org)

    walk!(
      ctx,
      "hr_order_hire",
      d,
      fn -> hr_call(a, :post, "/orders-for-signature/#{id}/print", d, %{}, @docx) end,
      false
    )

    refute o == d
  end

  test "H7 GET /working-calendar/print", %{a: a, o: o} = ctx do
    signer!(ctx, org!(a.schema_name))

    walk!(ctx, "hr_working_calendar", o, fn ->
      hr_call(a, :get, "/working-calendar/print", o, %{}, Map.put(@docx, "year", "2026"))
    end)
  end

  test "H8 GET /working-calendar/print-empty", %{a: a, o: o} = ctx do
    signer!(ctx, org!(a.schema_name))

    walk!(ctx, "hr_working_calendar", o, fn ->
      hr_call(a, :get, "/working-calendar/print-empty", o, %{}, Map.put(@docx, "year", "2030"))
    end)
  end

  test "H1 the PDF carries the layout standard and the state of the copy", %{a: a, o: o} do
    C.outdated!(a.schema_name, a.tenant_id, "hr_app_hire", "default")

    conn =
      hr_call(a, :get, "/employees/print-empty", o, %{}, %{"form" => "hr_app_hire"})

    assert_marks(conn, "standard", "outdated")
  end

  test "H13 an own template refuses the PDF of its language; the order stays approved",
       ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org, "male")
    id = approved_hiring!(ctx, card, org)
    C.active!(a.schema_name, "hr_order_hire", "ru")

    refused = hr_call(a, :post, "/orders/#{id}/print", o, %{}, %{"lang" => "ru"})
    assert refused.status == 422, refused.resp_body
    assert Jason.decode!(refused.resp_body)["detail"] == "pdf_own_template"
    assert {:ok, %{"state" => "approved"}} = Hr.Orders.get(a.schema_name, id)

    word = hr_call(a, :post, "/orders/#{id}/print", o, %{}, @docx)
    assert_marks(word, "own", "usable")

    kk = hr_call(a, :post, "/orders/#{id}/print", o, %{}, %{"lang" => "kk"})
    assert_marks(kk, "standard", "none")
  end

  test "H10 the copy of company A never changes the answer of company B", ctx do
    %{a: a, b: b, ob: ob} = ctx
    C.outdated!(a.schema_name, a.tenant_id, "hr_app_hire", "default")

    conn =
      hr_call(b, :get, "/employees/print-empty", ob, %{}, Map.put(@docx, "form", "hr_app_hire"))

    assert_marks(conn, "standard", "none")
    assert fallback_rows(b) == []
    assert fallback_rows(a) == []
  end

  test "H11 the permission of every route is unchanged", ctx do
    %{a: a, o: o, director: d} = ctx
    nobody = user!(a.schema_name).id
    id = Ecto.UUID.generate()

    routes = [
      {:get, "/employees/print-empty"},
      {:get, "/employees/#{id}/print"},
      {:get, "/orders/print-empty"},
      {:get, "/orders/print-register"},
      {:post, "/orders/#{id}/print"},
      {:get, "/working-calendar/print"},
      {:get, "/working-calendar/print-empty"}
    ]

    for {method, path} <- routes do
      assert hr_call(a, method, path, nobody).status == 403, path
      assert hr_call(a, method, path, d).status == 403, path
    end

    # the director's route answers the plain 404 to a caller without HrOrdersSignRead (INV-5):
    # the order is real, so only the permission tells the director (200) from the others
    org = org!(a.schema_name)
    signer!(ctx, org)
    order = approved_hiring!(ctx, card!(a.schema_name, org, "male"), org)
    sign = "/orders-for-signature/#{order}/print"
    assert hr_call(a, :post, sign, o).status == 404
    assert hr_call(a, :post, sign, nobody).status == 404
    assert hr_call(a, :post, sign, d).status == 200
  end

  test "H12 the two timesheet routes carry no header and keep their PDF", %{a: a, o: o} do
    for lang <- ["ru", "kk"], do: C.active!(a.schema_name, "hr_timesheet", lang)

    for path <- ["/timesheets/print-empty", "/timesheets/2026/3/print"] do
      conn = hr_call(a, :get, path, o, %{}, Map.merge(@docx, %{"year" => "2026", "month" => "3"}))
      assert conn.status == 200, "#{path}: #{conn.resp_body}"
      assert get_resp_header(conn, PrintHeaders.layout_header()) == []
      assert get_resp_header(conn, PrintHeaders.own_header()) == []

      pdf = hr_call(a, :get, path, o, %{}, %{"year" => "2026", "month" => "3", "lang" => "ru"})
      assert pdf.status == 200, "#{path}: #{pdf.resp_body}"
    end
  end

  # -- T-5472: the PDF of a form printed from a Word template, through the converter ---------

  defp contract_pdf(a, user, query \\ %{}),
    do:
      hr_call(a, :get, "/employees/print-empty", user, %{}, Map.put(query, "form", "hr_contract"))

  test "C1 switch off: the Word form has no PDF, nothing is sent", %{a: a, o: o} do
    url = StandIn.serve!(:pdf)
    StandIn.switch_on!(url, enabled: false)

    refused = contract_pdf(a, o)
    assert refused.status == 422, refused.resp_body
    assert Jason.decode!(refused.resp_body)["detail"] == "pdf_own_template"
    assert contract_pdf(a, o, @docx).status == 200
    refute_received {:converted, _}
  end

  test "C2 switch on: the PDF of the Word form is served, of the filled Word file", %{a: a, o: o} do
    StandIn.switch_on!(StandIn.serve!(:pdf))

    conn = contract_pdf(a, o, %{"lang" => "kk"})
    assert conn.status == 200, conn.resp_body
    assert conn.resp_body == StandIn.pdf()
    assert [type] = get_resp_header(conn, "content-type")
    assert type =~ "application/pdf"
    assert_marks(conn, "standard", "none")

    assert_received {:converted, body}
    [_, part] = String.split(body, "\r\n\r\n", parts: 2)
    {:ok, entries} = :zip.unzip(part |> String.split("\r\n--letflow") |> hd(), [:memory])
    refute :proplists.get_value(~c"word/document.xml", entries) =~ "{{"
  end

  test "C3 the tenant of the conversion is the session's, never an input", %{a: a, b: b, o: o} do
    StandIn.switch_on!(StandIn.serve!(:held))
    query = %{"tenant" => b.schema_name, "tenant_id" => b.tenant_id, "form" => "hr_contract"}
    test = self()

    request =
      Task.async(fn ->
        send(test, :started)
        hr_call(a, :get, "/employees/print-empty", o, %{}, query)
      end)

    assert_receive {:held, held}, 20_000
    assert :global.whereis_name({PdfConverter, a.schema_name, 1}) != :undefined
    assert :global.whereis_name({PdfConverter, b.schema_name, 1}) == :undefined

    send(held, :release)
    assert Task.await(request, 20_000).status == 200
  end

  test "C4 a user without the permission of the Word print is refused", %{a: a, director: d} do
    StandIn.switch_on!(StandIn.serve!(:pdf))

    for user <- [user!(a.schema_name).id, d] do
      assert contract_pdf(a, user, @docx).status == 403
      assert contract_pdf(a, user).status == 403
    end

    refute_received {:converted, _}
  end

  test "C5 each failure of the converter has its own code and offers Word", %{a: a, o: o} do
    cases = [
      {:refuses, [], "pdf_unavailable"},
      {:slow, [timeout_ms: 200], "pdf_unavailable"},
      {:html, [], "pdf_not_possible"},
      {:pdf, [max_output_bytes: 4], "pdf_not_possible"},
      {:pdf, [max_input_bytes: 100], "pdf_not_possible"},
      {:pdf, [max_per_tenant: 0], "pdf_busy"}
    ]

    for {mode, settings, code} <- cases do
      StandIn.switch_on!(StandIn.serve!(mode), settings)
      conn = contract_pdf(a, o)
      assert conn.status == 422, "#{code}: #{conn.resp_body}"
      assert Jason.decode!(conn.resp_body)["detail"] == code
      assert contract_pdf(a, o, @docx).status == 200
    end
  end

  test "C6 an outdated own copy: the PDF is of the standard Word form and says so",
       %{a: a, o: o} do
    StandIn.switch_on!(StandIn.serve!(:pdf))
    C.outdated!(a.schema_name, a.tenant_id, "hr_app_hire", "default")

    conn = hr_call(a, :get, "/employees/print-empty", o, %{}, %{"form" => "hr_app_hire"})
    assert conn.status == 200, conn.resp_body
    assert_marks(conn, "standard-fallback", "outdated")
    refute_received {:converted, _}
  end

  test "C7 a failed conversion of the order print leaves the order approved", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    id = approved_hiring!(ctx, card!(a.schema_name, org, "male"), org)
    C.active!(a.schema_name, "hr_order_hire", "ru")

    StandIn.switch_on!(StandIn.serve!(:refuses))
    failed = hr_call(a, :post, "/orders/#{id}/print", o, %{}, %{"lang" => "ru"})
    assert failed.status == 422, failed.resp_body
    assert Jason.decode!(failed.resp_body)["detail"] == "pdf_unavailable"
    assert {:ok, %{"state" => "approved"}} = Hr.Orders.get(a.schema_name, id)
    assert_received {:converted, _}

    StandIn.switch_on!(StandIn.serve!(:pdf))
    printed = hr_call(a, :post, "/orders/#{id}/print", o, %{}, %{"lang" => "ru"})
    assert printed.status == 200, printed.resp_body
    assert_marks(printed, "own", "usable")
    assert {:ok, %{"state" => "printed"}} = Hr.Orders.get(a.schema_name, id)
  end
end

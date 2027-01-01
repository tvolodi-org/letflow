defmodule Letflow.Modules.Hr.PrintFilledTest do
  @moduledoc """
  T-4437 (HR slice H3, build task B6; design `docs/bp/hr/h3-hiring.md` section 6): the FILLED
  print of the three hiring forms -- the hiring order, the hiring application and the
  tax-deduction statement -- and the empty print of the two card documents.

  Tests: F-1 the hiring order prints through the route that already exists and carries the
  position, the unit, the start date in Russian words, the salary in figures and in words, the
  company, the printed number, the signer and the acquaintance word in the gender of the card with
  an empty signature and date line; F-2 the application carries the request of the employee, the
  position, the unit and the dates in Russian words; F-3 the statement is the employee's own
  statement: the company, the BIN, the IIN, the nine ticks as boxes and the citizen word in the
  gender of the card, signed by the employee and not by the Director; F-4 the empty card print
  carries no employee data; F-5 the refusals: an unknown form is 422, an unknown or foreign card is
  the same 404 (INV-5) and a caller without `:HrAccess` is 403; F-6 the director reads the hiring
  fields of the order that waits for a signature and prints it in the language of the request;
  F-7 the salary in words states the same amount as the salary in figures: a salary with a tiyn
  is never rounded away (the tenge is truncated and the tiyn is printed after it).

  T-4438 (H3 B7) adds the two forms of the card that the order and the application do not carry:
  F-8 the labour contract prints the company, the number of the contract, the employee with the
  IIN and the identity document, the dates in Russian words, the salary in figures and in words
  and the probation; F-9 the personal sheet prints the card of the employee; F-10 the empty print
  of both forms carries no employee data.

  `async: false` (tenant provisioning). Invented people only (D-261).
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
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Records
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.CardPrint
  alias Letflow.Modules.Hr.OrderPrint
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4437-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4437-b")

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
    |> assign(:trace_id, "t4437-install-trace")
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

  # The hiring application of the card (step 1 of the hiring process).
  defp application!(schema, card, org) do
    put!(schema, "hr_hiring_application", %{
      "employee_id" => card,
      "application_date" => "2026-03-01",
      "wished_position_id" => org.position["record_id"],
      "wished_unit_id" => org.unit["record_id"],
      "wished_start_date" => "2026-03-15",
      "state" => "draft"
    })
  end

  # The contract of the card (step 2) and its register row. The register row carries the number of
  # the series: the platform allocates the number of a bound type when the row is created (the
  # binding `hr.contract` of the type), and the print of the contract reads that number. The row
  # carries the TERMS of the contract (REQ-941): the filled print of the contract is built from
  # the register row and not from the contract document (REQ-942), so the terms belong to the row.
  defp contract!(ctx, card, org) do
    contract =
      put!(ctx.a.schema_name, "hr_contract", %{
        "employee_id" => card,
        "contract_date" => "2026-03-01",
        "kind" => "open_ended",
        "start_date" => "2026-03-15",
        "position_id" => org.position["record_id"],
        "unit_id" => org.unit["record_id"],
        "work_place" => "Almaty",
        "salary" => 150_000,
        "probation_months" => 3,
        "probation_from" => "2026-03-15",
        "probation_to" => "2026-06-15",
        "state" => "approved"
      })

    put!(ctx.a.schema_name, "hr_contract_register", %{
      "contract_id" => contract,
      "contract_date" => "2026-03-01",
      "employee_id" => card,
      "kind" => "open_ended",
      "start_date" => "2026-03-15",
      "state" => "valid",
      "source" => "hiring",
      "position_id" => org.position["record_id"],
      "unit_id" => org.unit["record_id"],
      "work_place" => "Almaty",
      "salary" => 150_000,
      "probation_months" => 3,
      "probation_from" => "2026-03-15",
      "probation_to" => "2026-06-15"
    })

    contract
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
    |> assign(:trace_id, "t4437-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  # The text of a printed `.docx`: the runs of `word/document.xml` as one string.
  defp docx_text(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {name, _} -> name == ~c"word/document.xml" end)
    String.replace(xml, ~r/<[^>]*>/, " ")
  end

  defp content_type(conn),
    do: conn |> Plug.Conn.get_resp_header("content-type") |> List.first()

  test "F-1: the hiring order prints its own form, filled with the order", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org, "male")
    id = approved_hiring!(ctx, card, org)

    conn = hr_call(a, :post, "/orders/#{id}/print", o, %{}, %{"format" => "docx"})
    assert conn.status == 200, conn.resp_body

    assert content_type(conn) ==
             "application/vnd.openxmlformats-officedocument.wordprocessingml.document"

    text = docx_text(conn.resp_body)
    # the form of the kind (the hiring order), not the form of another kind
    assert text =~ "ПРИКАЗ о приеме на работу"
    # the position and the unit of the contract the order copies
    assert text =~ org.position["name"]
    assert text =~ org.unit["name"]
    # the start date in Russian words (the B4 function)
    assert text =~ "15 марта 2026 года"
    # the date of the order in Russian words as well (design section 6, "Russian words")
    assert text =~ "10 марта 2026 года"
    # the salary in figures and in Russian words
    assert text =~ "150000"
    assert text =~ "сто пятьдесят тысяч"
    # the company of the order and the signer (the Director of the company record)
    assert text =~ org.company["name"]
    assert text =~ "Invented Director"
    # the acquaintance word in the gender of the card (A-30)
    assert text =~ "Ознакомлен"
    refute text =~ "Ознакомлена"
    # the acquaintance line carries the word AND an empty signature and date line: the employee
    # signs the paper by hand (design section 6, "acquaintance line, empty")
    assert text =~ ~r/Подпись работника:\s+_/
    assert text =~ ~r/Дата ознакомления:\s+_/

    # the data of the print, read from the mapper itself
    {:ok, _form, data} = OrderPrint.data(a.schema_name, order!(a, id))
    assert data["position"] == org.position["name"]
    assert data["unit"] == org.unit["name"]
    assert data["start_date"] == "15 марта 2026 года"
    # the date of the order in Russian words
    assert data["order_date"] == "10 марта 2026 года"
    # the printed number of the order and the company
    assert data["number"] =~ "№"
    assert data["org_name"] == org.company["name"]
    assert data["signer"] == "Invented Director"
    # the salary in figures (the stored amount) and in Russian words (the B4 function)
    assert data["salary"] in ["150000", "150000.00"]
    assert data["salary_words"] == "сто пятьдесят тысяч"
    assert data["probation"] == "15 марта 2026 года - 15 июня 2026 года"
    assert data["acquaintance"] == "Ознакомлен"
    assert data["place"] == "Almaty"
    assert data["legal_basis"] == "Labour Code"
    assert data["employee"] == "Testov Aman Qyzmet"

    # the same order of a card of the other gender: the word follows the gender of the card
    # (a card is one org employee, so the second card has an employee of its own)
    other = card!(a.schema_name, org!(a.schema_name), "female")
    other_id = approved_hiring!(ctx, other, org)

    conn = hr_call(a, :post, "/orders/#{other_id}/print", o, %{}, %{"format" => "docx"})
    assert conn.status == 200, conn.resp_body
    assert docx_text(conn.resp_body) =~ "Ознакомлена"

    {:ok, _form, other_data} = OrderPrint.data(a.schema_name, order!(a, other_id))
    assert other_data["acquaintance"] == "Ознакомлена"
  end

  test "F-2: the hiring application prints the candidate, the position and the dates", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    card = card!(a.schema_name, org, "male")
    application!(a.schema_name, card, org)

    conn =
      hr_call(a, :get, "/employees/#{card}/print", o, %{}, %{
        "form" => "hr_app_hire",
        "format" => "docx"
      })

    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)
    assert text =~ "ЗАЯВЛЕНИЕ о приеме на работу"
    # the request of the employee: the sentence and the fields it names (design section 6)
    assert text =~ "Прошу принять меня на работу на следующих условиях:"
    assert text =~ "Testov Aman Qyzmet"
    assert text =~ org.position["name"]
    assert text =~ org.unit["name"]
    # the dates in Russian words (design section 6, "Russian words")
    assert text =~ "01 марта 2026 года"
    assert text =~ "15 марта 2026 года"

    {:ok, form, data} = CardPrint.data("hr_app_hire", a.schema_name, card, "ru")
    assert form == "hr_app_hire"
    assert data["employee"] == "Testov Aman Qyzmet"
    assert data["position"] == org.position["name"]
    assert data["unit"] == org.unit["name"]
    assert data["application_date"] == "01 марта 2026 года"
    assert data["start_date"] == "15 марта 2026 года"
    assert data["org_name"] == org.company["name"]
    # the application is the employee's document: the citizen word belongs to the statement
    refute Map.has_key?(data, "citizen")
    # and the signature line of the applicant carries the name alone: the applicant does not
    # hold the wished position yet, so no position stands under the line
    refute Map.has_key?(data, "applicant_position")
  end

  test "F-3: the tax-deduction statement is the employee's own statement, with the nine ticks",
       ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)

    card =
      card!(a.schema_name, org, "female", %{
        "tax_deduction_1" => true,
        "tax_deduction_3" => true,
        "tax_deduction_statement_date" => "2026-03-20"
      })

    conn =
      hr_call(a, :get, "/employees/#{card}/print", o, %{}, %{
        "form" => "hr_tax_ded",
        "format" => "docx"
      })

    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)
    assert text =~ "123456789012"
    assert text =~ "Гражданка"
    # the date of the statement in Russian words (design section 6, "Russian words")
    assert text =~ "20 марта 2026 года"
    # the title of the employee's statement (the platform requires a title block of every shipped
    # form: the tenant's own copy starts from it)
    assert text =~ "ЗАЯВЛЕНИЕ о налоговых вычетах"
    # the "to / from" lines and the confirmations of the Ministry form
    assert text =~ "Кому"
    assert text =~ "От кого"
    assert text =~ "Подтверждаю"
    # the EMPLOYEE signs the statement, not the Director of the company
    assert text =~ "Testov Aman Qyzmet"
    refute text =~ "Invented Director"
    # the ticks: a ticked line prints a ticked box, an unticked one an empty box
    assert text =~ "☑"
    assert text =~ "☐"

    {:ok, form, data} = CardPrint.data("hr_tax_ded", a.schema_name, card, "ru")
    assert form == "hr_tax_ded"
    assert data["org_name"] == org.company["name"]
    assert data["org_bin"] == org.company["bin"]
    assert data["iin"] == "123456789012"
    assert data["employee"] == "Testov Aman Qyzmet"
    assert data["statement_date"] == "20 марта 2026 года"
    assert data["citizen"] == "Гражданка"
    # the company signer is not on the employee's statement
    refute Map.has_key?(data, "signer")
    # the ticked lines print a ticked box, the unticked ones an empty box
    assert data["tax_deduction_1"] == "☑"
    assert data["tax_deduction_2"] == "☐"
    assert data["tax_deduction_3"] == "☑"
    assert data["tax_deduction_4"] == "☐"
  end

  test "F-4: the empty print of a card document carries no employee data", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    card = card!(a.schema_name, org, "male")

    conn =
      hr_call(a, :get, "/employees/print-empty", o, %{}, %{
        "form" => "hr_tax_ded",
        "format" => "docx"
      })

    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)
    refute text =~ "Testov"
    refute text =~ "123456789012"
    # the nine boxes of the deduction lines are the form's own furniture, so the empty print
    # carries the empty box of every line
    assert text =~ "☐"
    refute text =~ "☑"

    # the empty hiring application through the same route
    app =
      hr_call(a, :get, "/employees/print-empty", o, %{}, %{
        "form" => "hr_app_hire",
        "format" => "docx"
      })

    assert app.status == 200, app.resp_body
    app_text = docx_text(app.resp_body)
    assert app_text =~ "ЗАЯВЛЕНИЕ о приеме на работу"
    assert app_text =~ "Прошу принять меня на работу на следующих условиях:"
    refute app_text =~ "Testov"

    # the empty print reads no card: it is the platform template, so it is the same for a card
    # that exists and for one that does not
    assert hr_call(a, :get, "/employees/print-empty", o, %{}, %{"form" => "hr_tax_ded"}).status ==
             200

    assert hr_call(a, :get, "/employees/#{card}/print", o, %{}, %{"form" => "hr_tax_ded"}).status ==
             200
  end

  test "F-5: the refusals of the card print", ctx do
    %{a: a, b: b, o: o, ob: ob} = ctx
    org = org!(a.schema_name)
    card = card!(a.schema_name, org, "male")
    other = card!(b.schema_name, org!(b.schema_name), "male")

    # an unknown form is 422
    conn = hr_call(a, :get, "/employees/#{card}/print", o, %{}, %{"form" => "nope"})
    assert conn.status == 422
    assert conn.resp_body =~ "invalid_form"

    # an unknown card and a foreign card are the same 404 (INV-5)
    unknown =
      hr_call(a, :get, "/employees/#{Ecto.UUID.generate()}/print", o, %{}, %{
        "form" => "hr_app_hire"
      })

    foreign = hr_call(a, :get, "/employees/#{other}/print", o, %{}, %{"form" => "hr_app_hire"})
    assert unknown.status == 404
    assert foreign.status == 404
    assert unknown.resp_body == foreign.resp_body

    # the empty form of a kind this module does not print is 422
    assert hr_call(a, :get, "/employees/print-empty", o, %{}, %{"form" => "hr_order_hire"}).status ==
             422

    # a caller without :HrAccess is 403
    other_user = user!(a.schema_name).id

    assert hr_call(a, :get, "/employees/#{card}/print", other_user, %{}, %{
             "form" => "hr_app_hire"
           }).status == 403

    # another tenant's officer reads nothing of this tenant
    assert hr_call(b, :get, "/employees/#{card}/print", ob, %{}, %{"form" => "hr_app_hire"}).status ==
             404
  end

  test "F-6: the director reads and prints the hiring order with its own fields", ctx do
    %{a: a, director: d} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org, "male")
    id = approved_hiring!(ctx, card, org)

    # the order that waits for a signature carries the fields its own print carries
    conn = hr_call(a, :get, "/orders-for-signature/#{id}", d)
    assert conn.status == 200, conn.resp_body
    body = body_of(conn)
    assert body["kind"] == "hiring"
    assert body["position"] == org.position["name"]
    assert body["unit"] == org.unit["name"]
    assert body["start_date"] == "15 марта 2026 года"
    assert body["salary_words"] == "сто пятьдесят тысяч"
    assert body["acquaintance"] == "Ознакомлен"

    # the print of the director is in the language of the request
    kk =
      hr_call(a, :post, "/orders-for-signature/#{id}/print", d, %{}, %{
        "format" => "docx",
        "lang" => "kk"
      })

    assert kk.status == 200, kk.resp_body
    kk_text = docx_text(kk.resp_body)
    assert kk_text =~ "Бұйрықпен танысу"
    assert kk_text =~ "Танысқан"
    refute kk_text =~ "Ознакомлен"
  end

  # The order of the tenant, read back for the data of its print.
  defp order!(t, id) do
    {:ok, order} = Letflow.Modules.Hr.Orders.get(t.schema_name, id)
    order
  end

  test "F-7: the salary in words states the same amount as the salary in figures", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org, "male")

    # a salary with a tiyn (a hundredth of a tenge): the store keeps the amount as it was
    # written, and the salary field of the contract is a decimal (a JSON number).
    id = approved_hiring!(ctx, card, org, 150_000.5)

    conn = hr_call(a, :post, "/orders/#{id}/print", o, %{}, %{"format" => "docx"})
    assert conn.status == 200, conn.resp_body

    {:ok, _form, data} = OrderPrint.data(a.schema_name, order!(a, id))

    # the figures carry the stored amount with its tiyn
    assert data["salary"] == "150000.5"

    # and the words state the SAME amount: the whole tenge in words and the tiyn in digits.
    # The tenge is truncated, never rounded up: "сто пятьдесят тысяч один" would be 150001,
    # a different amount than the one the figures above state.
    assert data["salary_words"] == "сто пятьдесят тысяч тенге 50 тиын"
    refute data["salary_words"] =~ "один"

    # the printed form carries both lines
    text = docx_text(conn.resp_body)
    assert text =~ "150000.5"
    assert text =~ "сто пятьдесят тысяч тенге 50 тиын"
  end

  # T-4438 (H3 B7): the labour contract and the personal sheet.
  test "F-8: the labour contract prints its own form, filled with the contract", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)

    card =
      card!(a.schema_name, org, "male", %{
        "iin" => "123456789012",
        "id_doc_kind" => "Удостоверение личности",
        "id_doc_number" => "ID-001",
        "id_doc_issuer" => "Invented Authority",
        "id_doc_issue_date" => "2026-01-05"
      })

    contract!(ctx, card, org)

    conn =
      hr_call(a, :get, "/employees/#{card}/print", o, %{}, %{
        "form" => "hr_contract",
        "format" => "docx"
      })

    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)

    # the form of the contract, not the form of another document
    assert text =~ "ТРУДОВОЙ ДОГОВОР"
    # the company and its BIN, the employee, the position and the unit of the contract
    assert text =~ org.company["name"]
    assert text =~ org.company["bin"]
    assert text =~ "Testov Aman Qyzmet"
    assert text =~ org.position["name"]
    assert text =~ org.unit["name"]
    # the dates in Russian words (design section 6, "Russian words")
    assert text =~ "01 марта 2026 года"
    assert text =~ "15 марта 2026 года"
    # the salary in figures and in Russian words
    assert text =~ "150000"
    assert text =~ "сто пятьдесят тысяч"
    # the probation of the contract
    assert text =~ "15 марта 2026 года - 15 июня 2026 года"
    # the IIN and the identity document are ordinary fields (D-277): they print
    assert text =~ "123456789012"
    assert text =~ "ID-001"
    # the number of the contract (the number of its register row)
    assert text =~ "№ 01"

    # the data of the print, read from the mapper itself
    {:ok, form, data} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    assert form == "hr_contract"
    assert data["number"] == "№ 01"
    assert data["org_name"] == org.company["name"]
    assert data["org_bin"] == org.company["bin"]
    assert data["employee"] == "Testov Aman Qyzmet"
    assert data["position"] == org.position["name"]
    assert data["unit"] == org.unit["name"]
    assert data["contract_date"] == "01 марта 2026 года"
    assert data["start_date"] == "15 марта 2026 года"
    assert data["salary"] in ["150000", "150000.00"]
    assert data["salary_words"] == "сто пятьдесят тысяч"
    assert data["probation"] == "15 марта 2026 года - 15 июня 2026 года"
    assert data["kind"] == "бессрочный"
    assert data["iin"] == "123456789012"
    assert data["id_doc_number"] == "ID-001"
    assert data["id_doc_issue_date"] == "05 января 2026 года"
    assert data["work_place"] == "Almaty"
    # the employer is the director of the company (the Company signer)
    assert data["employer"] == "Invented Director"
    assert data["employer_position"] == "Director"

    # the place of the conclusion is the optional field of the register row: this row names none, so it stays blank
    assert data["place"] == ""
  end

  test "F-9: the personal sheet prints the card of the employee", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)

    card =
      card!(a.schema_name, org, "female", %{
        "birth_date" => "1990-04-17",
        "birth_place" => "Almaty",
        "citizenship" => "Kazakhstan",
        "registration_address" => "Invented Street 1",
        "residence_address" => "Invented Street 2",
        "family_data" => "Invented Family",
        "education" => "Invented Education",
        "pensioner" => false,
        "disability" => true,
        "status" => "working"
      })

    conn =
      hr_call(a, :get, "/employees/#{card}/print", o, %{}, %{
        "form" => "hr_pers_sheet",
        "format" => "docx"
      })

    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)
    assert text =~ "ЛИЧНЫЙ ЛИСТ РАБОТНИКА"
    # the name fields of the card are printed one by one (the sheet is the card itself)
    assert text =~ "Testov"
    assert text =~ "Aman"
    assert text =~ "Qyzmet"
    assert text =~ "17 апреля 1990 года"
    assert text =~ "Almaty"
    assert text =~ "Invented Street 1"
    assert text =~ "Invented Education"

    {:ok, form, data} = CardPrint.data("hr_pers_sheet", a.schema_name, card, "ru")
    assert form == "hr_pers_sheet"
    assert data["personnel_number"] == org.employee_code
    assert data["surname"] == "Testov"
    assert data["name"] == "Aman"
    assert data["patronymic"] == "Qyzmet"
    assert data["gender"] == "женский"
    assert data["birth_date"] == "17 апреля 1990 года"
    assert data["birth_place"] == "Almaty"
    assert data["citizenship"] == "Kazakhstan"
    assert data["registration_address"] == "Invented Street 1"
    assert data["residence_address"] == "Invented Street 2"
    assert data["family_data"] == "Invented Family"
    assert data["education"] == "Invented Education"
    # the two flags and the status are the wording of the template
    assert data["pensioner"] == "нет"
    assert data["disability"] == "да"
    assert data["status"] == "работает"
    assert data["position"] == org.position["name"]
    assert data["unit"] == org.unit["name"]
  end

  test "F-11: the personal sheet prints the NAME of the dictionary code the card stores (T-5085)",
       ctx do
    %{a: a} = ctx
    org = org!(a.schema_name)

    card =
      card!(a.schema_name, org, "female", %{
        "citizenship" => "KZ",
        "id_doc_kind" => "passport",
        "id_doc_issuer" => "mia",
        "education" => "higher"
      })

    # the card stores the CODE of the value of the dictionary; the print shows the NAME of it in the language
    # of the print
    {:ok, _form, data} = CardPrint.data("hr_pers_sheet", a.schema_name, card, "ru")
    assert data["citizenship"] == "Казахстан"
    assert data["id_doc_kind"] == "Паспорт гражданина"
    assert data["id_doc_issuer"] == "Министерство внутренних дел"
    assert data["education"] == "Высшее"

    {:ok, _form, data_kk} = CardPrint.data("hr_pers_sheet", a.schema_name, card, "kk")
    assert data_kk["citizenship"] == "Қазақстан"
    assert data_kk["id_doc_kind"] == "Азаматтың төлқұжаты"
    assert data_kk["id_doc_issuer"] == "Ішкі істер министрлігі"
    assert data_kk["education"] == "Жоғары білім"
  end

  test "F-12: an old free-text value of a dictionary field prints as it is (T-5085)", ctx do
    %{a: a} = ctx
    org = org!(a.schema_name)

    card =
      card!(a.schema_name, org, "female", %{
        "citizenship" => "Kazakhstan, old text",
        "id_doc_kind" => "passport",
        "education" => "Invented Education"
      })

    # a value no dictionary holds is not rewritten: the print shows it as it is
    {:ok, _form, data} = CardPrint.data("hr_pers_sheet", a.schema_name, card, "ru")
    assert data["citizenship"] == "Kazakhstan, old text"
    assert data["education"] == "Invented Education"
    # the value of the dictionary next to it is still named
    assert data["id_doc_kind"] == "Паспорт гражданина"
  end

  test "F-10: the empty print of the two forms of the card carries no employee data", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    card = card!(a.schema_name, org, "male")

    for form <- ["hr_contract", "hr_pers_sheet"] do
      conn =
        hr_call(a, :get, "/employees/print-empty", o, %{}, %{"form" => form, "format" => "docx"})

      assert conn.status == 200, conn.resp_body
      text = docx_text(conn.resp_body)
      refute text =~ "Testov"
      refute text =~ "123456789012"
      refute text =~ "№ 01"
    end

    # the filled print of the same forms carries the employee: the refutes above can fail
    contract!(ctx, card, org)

    filled =
      hr_call(a, :get, "/employees/#{card}/print", o, %{}, %{
        "form" => "hr_contract",
        "format" => "docx"
      })

    assert filled.status == 200, filled.resp_body
    assert docx_text(filled.resp_body) =~ "Testov Aman Qyzmet"
  end
end

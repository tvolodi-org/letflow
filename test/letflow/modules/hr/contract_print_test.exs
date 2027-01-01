defmodule Letflow.Modules.Hr.ContractPrintTest do
  @moduledoc """
  REQ-942 (SR-21, BP-HR-35): the FILLED print of the labour contract is built from the LABOUR
  CONTRACT REGISTER ROW of the employee and not from the contract document.

  Tests P1 to P7 of the task: P1 the print reads the register (the printed terms follow the
  register row and do NOT follow the `hr_contract` document of the card); P2 the number is the
  number of the register row, padded as the series pads it, and a row without a number prints an
  empty cell; P3 a card without a register row prints empty terms and no number, and the other
  documents of that card are unchanged; P4 a row posted before the register carried the terms
  prints its number and its dates and no salary, no position, no unit, no probation and no place
  of work; P5 the position and the unit are those of the register row and not those of the
  assignment row (a transfer); P6 the print in Russian and in Kazakh, and the refusal of the
  English print; P7 the refusals of the print stay.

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
  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.FormTemplate
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.FormTemplateDocx, as: D
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.CardPrint
  alias Letflow.Modules.Hr.LeaveMovements
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.NumberSequences
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  @contract "hr_contract"
  @register "hr_contract_register"
  @assignment "hr_assignment"

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t5149-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t5149-b")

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
    grant!(a.schema_name, :TASK_WORKER, ["HrAccess"], officer.id)
    holds_role!(officer.id, ["TASK_WORKER"])

    officer_b = user!(b.schema_name)
    grant!(b.schema_name, :TASK_WORKER, ["HrAccess"], officer_b.id)
    holds_role!(officer_b.id, ["TASK_WORKER"])

    # A caller with no grant: the HR permission is in no catch-all (T-4555).
    stranger = user!(a.schema_name).id
    holds_role!(stranger, ["TENANT_ADMIN"])

    # The director of the company: the print of the order that waits for a signature is his,
    # and it is the print that writes the print log line of the module.
    director = user!(a.schema_name).id
    grant!(a.schema_name, :PROCESS_OPERATOR, ["HrOrdersSignRead"], director)
    holds_role!(director, ["PROCESS_OPERATOR"])

    {:ok, a: a, b: b, o: officer.id, ob: officer_b.id, stranger: stranger, director: director}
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
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-5149 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t5149-install-trace")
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

  # The org structure of the card: the company (the legal entity), the site, the unit, the
  # position and the employee the card points at.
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
      site: site,
      unit: unit,
      position: position,
      employee: employee["record_id"],
      employee_code: employee["code"]
    }
  end

  # A second unit and position of the company (a transfer): the employee works there since, the
  # terms of the contract stay the ones that were agreed.
  defp other_unit!(schema, org) do
    n = System.unique_integer([:positive])
    o = fn -> %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()} end

    {:ok, unit} =
      Org.create_unit(
        schema,
        %{
          "code" => "UX#{n}",
          "name" => "Other Unit #{n}",
          "legal_entity_id" => org.company["record_id"],
          "site_id" => org.site["record_id"]
        },
        o.()
      )

    {:ok, position} =
      Org.create_position(
        schema,
        %{
          "code" => "PX#{n}",
          "name" => "Other Position #{n}",
          "org_unit_id" => unit["record_id"]
        },
        o.()
      )

    %{unit: unit, position: position}
  end

  # An invented card of the tenant (the generic routes refuse the managed type).
  defp card!(schema, org, extra \\ %{}) do
    fv =
      Map.merge(
        %{
          "org_employee_id" => org.employee,
          "surname" => "Testov",
          "name" => "Aman",
          "patronymic" => "Qyzmet",
          "gender" => "male",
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

  # The field values of a record of the tenant.
  defp values(schema, type, id) do
    q =
      from(r in Latest,
        where: r.entity_type == ^type and r.record_id == ^id,
        select: r.field_values
      )

    Repo.one(q, prefix: schema) || %{}
  end

  # Rewrites a record of the tenant: the changed fields move, the others stay.
  defp rewrite!(schema, type, id, changes) do
    attrs = %{
      entity_type: type,
      record_id: id,
      field_values: Map.merge(values(schema, type, id), changes),
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: invented record)
    {:ok, _} = Records.update_record(attrs, schema, ManagedTypes.owner_for!(Hr))
    :ok
  end

  # The terms of a labour contract: the row of the register carries them (REQ-941) and the
  # contract document carries them too (the document of the step of the hiring).
  defp terms(org, extra \\ %{}) do
    Map.merge(
      %{
        "contract_date" => "2026-03-01",
        "kind" => "open_ended",
        "start_date" => "2026-03-15",
        "position_id" => org.position["record_id"],
        "unit_id" => org.unit["record_id"],
        "work_place" => "Almaty",
        "salary" => 150_000,
        "probation_months" => 3,
        "probation_from" => "2026-03-15",
        "probation_to" => "2026-06-15"
      },
      extra
    )
  end

  # The contract document of the card and its labour contract register row: the row is the
  # source of the print (REQ-942), the document is the one of the step of the hiring.
  defp contract!(ctx, card, org, extra \\ %{}) do
    values = terms(org, extra)

    contract =
      put!(
        ctx.a.schema_name,
        @contract,
        Map.merge(values, %{"employee_id" => card, "state" => "approved"})
      )

    row =
      put!(
        ctx.a.schema_name,
        @register,
        Map.merge(values, %{
          "contract_id" => contract,
          "employee_id" => card,
          "state" => "valid",
          "source" => "hiring"
        })
      )

    %{contract: contract, row: row}
  end

  # A register row WITHOUT a probation: the row carries neither the months nor the period of the
  # probation, so the clauses of the file that state a probation are left out of the print
  # (REQ-960 slice 1).
  defp contract_without_probation!(ctx, card, org, extra) do
    values =
      terms(org, extra)
      |> Map.drop(["probation_months", "probation_from", "probation_to"])

    contract =
      put!(
        ctx.a.schema_name,
        @contract,
        Map.merge(values, %{"employee_id" => card, "state" => "approved"})
      )

    row =
      put!(
        ctx.a.schema_name,
        @register,
        Map.merge(values, %{
          "contract_id" => contract,
          "employee_id" => card,
          "state" => "valid",
          "source" => "hiring"
        })
      )

    %{contract: contract, row: row}
  end

  # A register row posted BEFORE the register carried the terms: the number and the dates of the
  # contract and nothing else (the terms are entered on the card, REQ-941).
  defp old_row!(ctx, card, org) do
    contract =
      put!(
        ctx.a.schema_name,
        @contract,
        Map.merge(terms(org), %{"employee_id" => card, "state" => "approved"})
      )

    put!(ctx.a.schema_name, @register, %{
      "contract_id" => contract,
      "contract_date" => "2026-03-01",
      "employee_id" => card,
      "kind" => "open_ended",
      "start_date" => "2026-03-15",
      "state" => "valid"
    })
  end

  # The Company signer of the company (the printed forms carry its name and title).
  defp signer!(ctx, org) do
    conn =
      hr_call(ctx.a, :post, "/signers", ctx.o, %{
        "legal_entity_id" => org.company["record_id"],
        "name" => "Invented Director",
        "title" => "Director",
        # T-5366: the basis and the preambles a company's own template may name
        "basis" => "charter",
        "preamble_ru" => "в лице директора",
        "preamble_kk" => "директор атынан",
        "valid_from" => "2026-01-01"
      })

    assert conn.status == 201, conn.resp_body
    :ok
  end

  # An approved contract of the card (step 2) and the hiring order that cites it (step 3).
  defp approved_hiring!(ctx, card, org) do
    contract =
      put!(
        ctx.a.schema_name,
        @contract,
        Map.merge(terms(org), %{"employee_id" => card, "state" => "approved"})
      )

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
    |> assign(:trace_id, "t5149-trace")
    |> HrRouter.call(@hr_opts)
  end

  # The filled print of the labour contract of the card, through the route.
  defp print(ctx, card, user_id, query \\ %{}) do
    hr_call(
      ctx.a,
      :get,
      "/employees/#{card}/print",
      user_id,
      %{},
      Map.merge(%{"form" => "hr_contract", "format" => "docx"}, query)
    )
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  # The text of a printed `.docx` as a reader sees it: the runs of a paragraph joined (Word
  # splits words across runs), paragraphs and breaks as one space, spaces collapsed.
  defp docx_text(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {name, _} -> name == ~c"word/document.xml" end)

    xml
    |> String.replace(~r/<\/w:p>|<w:tab\/>|<w:br\/>/, " ")
    |> String.replace(~r/<[^>]*>/, "")
    |> String.replace(~r/[\s\x{A0}]+/u, " ")
  end

  defp audits(schema, action) do
    Repo.all(
      from(e in Letflow.Audit.Entry, where: e.action == ^action, select: e),
      prefix: schema
    )
  end

  test "P1: the print reads the register row and not the contract document", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org)
    %{contract: contract, row: row} = contract!(ctx, card, org)

    # the terms of the print are the terms of the register row
    {:ok, _form, data} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    assert data["salary"] == "150000"
    assert data["salary_words"] == "сто пятьдесят тысяч"
    assert data["work_place"] == "Almaty"
    assert data["position"] == org.position["name"]
    assert data["unit"] == org.unit["name"]
    assert data["contract_date"] == "01 марта 2026 года"
    assert data["start_date"] == "15 марта 2026 года"
    assert data["kind"] == "бессрочный"

    conn = print(ctx, card, o)
    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)
    assert text =~ "150000"

    # the register row changes: the printed terms change with it
    rewrite!(a.schema_name, @register, row, %{"salary" => 200_000, "work_place" => "Astana"})

    {:ok, _form, data} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    assert data["salary"] == "200000"
    assert data["salary_words"] == "двести тысяч"
    assert data["work_place"] == "Astana"

    conn = print(ctx, card, o)
    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)
    assert text =~ "200000"
    refute text =~ "150000"

    # the contract DOCUMENT changes: the printed terms do not move with it
    rewrite!(a.schema_name, @contract, contract, %{
      "salary" => 300_000,
      "work_place" => "Shymkent"
    })

    {:ok, _form, data} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    assert data["salary"] == "200000"
    assert data["work_place"] == "Astana"
    refute data["work_place"] == "Shymkent"

    conn = print(ctx, card, o)
    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)
    assert text =~ "200000"
    refute text =~ "300000"
  end

  test "P2: the number is the number of the register row; a row without a number prints an empty cell",
       ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)
    %{row: row} = contract!(ctx, card, org)

    # the number of the row, padded as the series pads it
    {:ok, _form, data} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    assert data["number"] == "№ 01"

    conn = print(ctx, card, o)
    assert conn.status == 200, conn.resp_body
    assert docx_text(conn.resp_body) =~ "№ 01"

    # the number of the row is taken back: the row carries no number and the cell is empty
    assert {:ok, %{outcome: "returned"}} =
             NumberSequences.cancel_number(@register, row, Ecto.UUID.generate(), a.schema_name)

    {:ok, _form, data} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    assert data["number"] == ""

    conn = print(ctx, card, o)
    assert conn.status == 200, conn.resp_body

    # the requisites carry the word "№" of the identity document: the number of the contract is "№" and a digit
    refute docx_text(conn.resp_body) =~ ~r/№\s*\d/u
  end

  test "P3: a card without a register row prints empty terms and no number", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org, %{"tax_deduction_1" => true})

    # a contract document that was never posted to the register
    put!(
      a.schema_name,
      @contract,
      Map.merge(terms(org), %{"employee_id" => card, "state" => "approved"})
    )

    {:ok, _form, data} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    assert data["number"] == ""
    assert data["contract_date"] == ""
    assert data["start_date"] == ""
    assert data["end_date"] == ""
    assert data["kind"] == ""
    assert data["position"] == ""
    assert data["employee_position"] == ""
    assert data["unit"] == ""
    assert data["salary"] == ""
    assert data["salary_words"] == ""
    assert data["probation"] == ""
    assert data["work_place"] == ""

    # the identity of the employee and the company still print
    assert data["employee"] == "Testov Aman Qyzmet"
    assert data["iin"] == "123456789012"
    assert data["org_name"] == org.company["name"]
    assert data["org_bin"] == org.company["bin"]

    # the employer line is the signer who is valid on the date of the contract, and a card
    # without a register row has no contract date: nothing is invented
    assert data["employer"] == ""
    assert data["employer_position"] == ""

    conn = print(ctx, card, o)
    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)
    assert text =~ "Testov Aman Qyzmet"
    refute text =~ "150000"
    refute text =~ "Almaty"
    refute text =~ ~r/№\s*\d/u

    # the clauses that depend on the contract: a card without a register row has no contract
    # that carries a term or a probation, so it prints the BLANK form of the file: every clause
    # of the file with its value slot empty and the name of no placeholder (the choice the BA
    # confirms, REQ-960 criterion 4)
    assert text =~ ~r/заключается сроком на _+ и вступает в силу _+\./
    assert text =~ ~r/испытательным сроком – _+ с начала/
    refute text =~ "term_length"
    refute text =~ "prolongation_range"
    refute text =~ "probation_months"

    # the other documents of that card are unchanged
    {:ok, _form, statement} = CardPrint.data("hr_tax_ded", a.schema_name, card, "ru")
    assert statement["employee"] == "Testov Aman Qyzmet"
    assert statement["iin"] == "123456789012"
    assert statement["tax_deduction_1"] == "☑"

    {:ok, _form, sheet} = CardPrint.data("hr_pers_sheet", a.schema_name, card, "ru")
    assert sheet["surname"] == "Testov"
    assert sheet["position"] == org.position["name"]

    statement_conn =
      hr_call(a, :get, "/employees/#{card}/print", o, %{}, %{
        "form" => "hr_tax_ded",
        "format" => "docx"
      })

    assert statement_conn.status == 200, statement_conn.resp_body
    assert docx_text(statement_conn.resp_body) =~ "Testov Aman Qyzmet"
  end

  test "P4: a row posted before the terms existed prints its number and its dates and no terms",
       ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org)
    old_row!(ctx, card, org)

    {:ok, _form, data} = CardPrint.data("hr_contract", a.schema_name, card, "ru")

    # the number and the dates of the contract are there
    assert data["number"] == "№ 01"
    assert data["contract_date"] == "01 марта 2026 года"
    assert data["start_date"] == "15 марта 2026 года"
    assert data["kind"] == "бессрочный"

    # the terms the row does not carry are empty: nothing is invented
    assert data["salary"] == ""
    assert data["salary_words"] == ""
    assert data["position"] == ""
    assert data["employee_position"] == ""
    assert data["unit"] == ""
    assert data["probation"] == ""
    assert data["work_place"] == ""

    # the identity of the employee and the company still print
    assert data["employee"] == "Testov Aman Qyzmet"
    assert data["org_name"] == org.company["name"]

    conn = print(ctx, card, o)
    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)
    assert text =~ "№ 01"
    assert text =~ "01 марта 2026 года"
    refute text =~ "150000"
    refute text =~ "Almaty"
  end

  test "P5: the position and the unit are those of the register row, not of the assignment row",
       ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)
    other = other_unit!(a.schema_name, org)
    contract!(ctx, card, org)

    # the assignment row of a transfer: the employee works in another unit since
    put!(a.schema_name, @assignment, %{
      "employee_id" => card,
      "unit_id" => other.unit["record_id"],
      "position_id" => other.position["record_id"],
      "from_date" => "2026-04-01"
    })

    {:ok, _form, data} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    assert data["position"] == org.position["name"]
    assert data["unit"] == org.unit["name"]
    refute data["position"] == other.position["name"]
    refute data["unit"] == other.unit["name"]

    conn = print(ctx, card, o)
    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)
    assert text =~ org.position["name"]
    assert text =~ org.unit["name"]
    refute text =~ other.position["name"]
    refute text =~ other.unit["name"]
  end

  test "P6: the print is in Russian and in Kazakh; the English print is refused", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)
    contract!(ctx, card, org)

    ru = print(ctx, card, o)
    assert ru.status == 200, ru.resp_body
    ru_text = docx_text(ru.resp_body)
    assert ru_text =~ "заключается на неопределенный срок"

    kk = print(ctx, card, o, %{"lang" => "kk"})
    assert kk.status == 200, kk.resp_body
    kk_text = docx_text(kk.resp_body)
    assert kk_text =~ "белгісіз мерзімге жасалады"

    # the English print is refused: the form has no English text, so it is never printed half
    en = print(ctx, card, o, %{"lang" => "en"})
    assert en.status == 422
    assert en.resp_body =~ "invalid_lang"
  end

  test "P7: the refusals of the print stay", ctx do
    %{a: a, b: b, o: o, ob: ob, stranger: stranger, director: director} = ctx
    org = org!(a.schema_name)
    card = card!(a.schema_name, org)
    foreign = card!(b.schema_name, org!(b.schema_name))
    contract!(ctx, card, org)

    # a caller without :HrAccess is refused on the route (403)
    assert print(ctx, card, stranger).status == 403

    # a card that is not one of this tenant is the same 404 as an unknown one (INV-5)
    unknown = print(ctx, Ecto.UUID.generate(), o)
    other = print(ctx, foreign, o)
    assert unknown.status == 404
    assert other.status == 404
    assert unknown.resp_body == other.resp_body

    # another tenant's officer reads nothing of this tenant
    assert hr_call(b, :get, "/employees/#{card}/print", ob, %{}, %{
             "form" => "hr_contract",
             "format" => "docx"
           }).status == 404

    # the form, the format and the language the print does not know
    form = print(ctx, card, o, %{"form" => "nope"})
    assert form.status == 422
    assert form.resp_body =~ "invalid_form"

    format = print(ctx, card, o, %{"format" => "xml"})
    assert format.status == 422
    assert format.resp_body =~ "invalid_format"

    lang = print(ctx, card, o, %{"lang" => "en"})
    assert lang.status == 422
    assert lang.resp_body =~ "invalid_lang"

    # the print of a card document writes nothing: it is a read
    before = count_records(a.schema_name)
    conn = print(ctx, card, o)
    assert conn.status == 200, conn.resp_body
    assert count_records(a.schema_name) == before
    assert audits(a.schema_name, "hr.order_printed_by_signer") == []

    # the print log line of the module is written: the print of the order that waits for a
    # signature writes its own line (the state of the order is not touched by that print)
    order_org = org!(a.schema_name)
    order_card = card!(a.schema_name, order_org)
    order = approved_hiring!(ctx, order_card, order_org)

    signed =
      hr_call(a, :post, "/orders-for-signature/#{order}/print", director, %{}, %{
        "format" => "docx"
      })

    assert signed.status == 200, signed.resp_body
    assert [_line] = audits(a.schema_name, "hr.order_printed_by_signer")
  end

  # REQ-960 slice 1: the wording of the labour contract is the wording of the owner's reference
  # contract (the eleven sections and every clause, in Russian and in Kazakh), and the facts of
  # ONE contract are printed in the place the wording names them.

  test "P8: the print carries the eleven sections of the file and the facts in their place",
       ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org)
    # the place of work is INVENTED (D-261): no fact of the reference contract is in a test
    contract!(ctx, card, org, %{"work_place" => "Astana"})

    conn = print(ctx, card, o)
    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)

    # the eleven sections of the file, in the order of the file
    headings = [
      "ПРЕДМЕТ ДОГОВОРА",
      "ПРАВА И ОБЯЗАННОСТИ РАБОТНИКА",
      "ПРАВА И ОБЯЗАННОСТИ РАБОТОДАТЕЛЯ",
      "РАБОЧЕЕ ВРЕМЯ, ВРЕМЯ ОТДЫХА И ОТПУСК",
      "ОПЛАТА ТРУДА",
      "СРОК ДЕЙСТВИЯ ДОГОВОРА, УСЛОВИЯ ПРЕКРАЩЕНИЯ ДОГОВОРА",
      "ОТВЕТСТВЕННОСТЬ СТОРОН",
      "ПЕРСОНАЛЬНЫЕ ДАННЫЕ РАБОТНИКОВ",
      "ПРОЧИЕ УСЛОВИЯ",
      "ЗАКЛЮЧИТЕЛЬНЫЕ ПОЛОЖЕНИЯ",
      "РЕКВИЗИТЫ И ПОДПИСИ СТОРОН"
    ]

    positions =
      for h <- headings do
        {pos, _} = :binary.match(text, h)
        pos
      end

    assert positions == Enum.sort(positions)

    # a clause of the file, with the value of the fact in the place the wording names it
    assert text =~ "на должность #{org.position["name"]} ("
    assert text =~ "Место работы:"
    assert text =~ "составляет 150000 (сто пятьдесят тысяч) тенге"
    assert text =~ "является 15 марта 2026 года."
    # the file names the probation by its dates
    assert text =~ "испытательным сроком – 15 марта 2026 года"

    # the name of a placeholder is never printed
    refute text =~ "{{"
  end

  test "P9: a clause of the file is printed only for a contract that carries its fact", ctx do
    %{a: a, o: o} = ctx

    # the clauses that state a TERM
    term_clauses = [
      "Настоящий Договор заключается сроком на",
      "Датой окончания осуществления трудовых обязанностей",
      "При истечении срока Договора он может быть продлен",
      "он считается продленным на тот же срок",
      "Договор считается продленным Сторонами на неопределенный срок"
    ]

    # the clauses that state a PROBATION
    probation_clauses = [
      "принимается c испытательным сроком",
      "При отрицательном результате работы Работника"
    ]

    # a FIXED-TERM row with a probation: every clause of the file that names a fact prints
    fixed_org = org!(a.schema_name)
    signer!(ctx, fixed_org)
    fixed = card!(a.schema_name, fixed_org)
    contract!(ctx, fixed, fixed_org, %{"kind" => "fixed_term", "probation_months" => 3})

    conn = print(ctx, fixed, o)
    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)

    for clause <- term_clauses, do: assert(text =~ clause, clause)
    for clause <- probation_clauses, do: assert(text =~ clause, clause)

    # this row carries no end date, so no term and no renewal can be derived: the value slot prints
    # BLANK -- nothing is invented -- and the name of the placeholder is never printed
    assert text =~ ~r/сроком на _+ и вступает в силу/
    refute text =~ "{{"

    # an OPEN-ENDED row: none of the clauses that state a term prints
    open_org = org!(a.schema_name)
    signer!(ctx, open_org)
    open = card!(a.schema_name, open_org)
    contract!(ctx, open, open_org, %{"kind" => "open_ended"})

    conn = print(ctx, open, o)
    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)

    for clause <- term_clauses, do: refute(text =~ clause, clause)

    # a row WITHOUT a probation: neither of the clauses that state a probation prints
    plain_org = org!(a.schema_name)
    signer!(ctx, plain_org)
    without = card!(a.schema_name, plain_org)
    contract_without_probation!(ctx, without, plain_org, %{"kind" => "fixed_term"})

    conn = print(ctx, without, o)
    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)

    for clause <- probation_clauses, do: refute(text =~ clause, clause)

    # an OPEN-ENDED row WITHOUT a probation: neither of the clauses that state a term prints
    # and neither of the clauses that state a probation prints
    open_plain_org = org!(a.schema_name)
    signer!(ctx, open_plain_org)
    open_plain = card!(a.schema_name, open_plain_org)
    contract_without_probation!(ctx, open_plain, open_plain_org, %{"kind" => "open_ended"})

    conn = print(ctx, open_plain, o)
    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)

    for clause <- term_clauses, do: refute(text =~ clause, clause)
    for clause <- probation_clauses, do: refute(text =~ clause, clause)

    # the second sentence of 1.2 (the position is a materially responsible one) is in NO print:
    # the platform holds no mark of material responsibility on a position
    for card_id <- [fixed, open, without, open_plain] do
      conn = print(ctx, card_id, o)
      assert conn.status == 200, conn.resp_body
      refute docx_text(conn.resp_body) =~ "материально-ответственным лицом"
    end
  end

  test "P10: the print is in the wording of the file in Russian and in Kazakh", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org)
    contract!(ctx, card, org)

    ru = print(ctx, card, o)
    assert ru.status == 200, ru.resp_body
    ru_text = docx_text(ru.resp_body)

    assert ru_text =~ "ПРЕДМЕТ ДОГОВОРА"
    assert ru_text =~ "Работник принимается на работу"

    kk = print(ctx, card, o, %{"lang" => "kk"})
    assert kk.status == 200, kk.resp_body
    kk_text = docx_text(kk.resp_body)

    assert kk_text =~ "ШАРТ МӘНІ"
    assert kk_text =~ "Жұмыс басталу мерзімі"

    # a Kazakh print of the form carries no draft notice of the catalog: the wording of the file
    # is not a machine draft. The refute reads the notice of the catalog ITSELF, so it can fail.
    notice = FormPrint.catalog_text(FormPrint.catalog(), "draft_notice", "kk")
    assert notice != ""
    refute kk_text =~ notice
  end

  test "P11: the place of the conclusion follows the register row; the facts the platform lacks print blank",
       ctx do
    %{a: a} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org)
    %{row: row} = contract!(ctx, card, org, %{"conclusion_place" => "Astana"})

    {:ok, _form, data} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    assert data["place"] == "Astana"

    # the source is the register row: a change of the row changes the fact
    rewrite!(a.schema_name, @register, row, %{"conclusion_place" => "Shymkent"})
    {:ok, _form, data} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    assert data["place"] == "Shymkent"

    for key <- ~w(employer_address employer_bank employer_email employee_email employee_bank) do
      assert data[key] == "", key
    end

    # a row that names no place prints the place blank
    rewrite!(a.schema_name, @register, row, %{"conclusion_place" => ""})
    {:ok, _form, data2} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    assert data2["place"] == ""
  end

  test "P12: the citizenship and the two addresses come from the card; a card without them prints blank",
       ctx do
    %{a: a} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)

    card =
      card!(a.schema_name, org, %{
        "citizenship" => "KZ",
        "registration_address" => "Invented Street 1",
        "residence_address" => "Invented Street 2"
      })

    contract!(ctx, card, org)

    {:ok, _form, data} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    assert data["citizenship"] == "Казахстан"
    assert data["registration_address"] == "Invented Street 1"
    assert data["residence_address"] == "Invented Street 2"

    {:ok, _form, data_kk} = CardPrint.data("hr_contract", a.schema_name, card, "kk")
    assert data_kk["citizenship"] == "Қазақстан"

    # the source is the card: a change of the card changes the facts, and the two addresses are not swapped
    rewrite!(a.schema_name, "hr_employee_card", card, %{
      "registration_address" => "Invented Street 3",
      "residence_address" => "Invented Street 4"
    })

    {:ok, _form, data2} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    assert data2["registration_address"] == "Invented Street 3"
    assert data2["residence_address"] == "Invented Street 4"

    rewrite!(a.schema_name, "hr_employee_card", card, %{
      "citizenship" => "",
      "registration_address" => "",
      "residence_address" => ""
    })

    {:ok, _form, data3} = CardPrint.data("hr_contract", a.schema_name, card, "ru")

    for key <- ~w(citizenship registration_address residence_address) do
      assert data3[key] == "", key
    end
  end

  # The records of the tenant (the print of a card document writes none).
  defp count_records(schema) do
    Repo.one(
      from(r in Latest, select: count(r.record_id)),
      prefix: schema
    )
  end

  test "P13: the Kazakh print carries Kazakh words for the dates, the salary and the probation",
       ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org)
    contract!(ctx, card, org)

    {:ok, _form, ru} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    {:ok, _form, kk} = CardPrint.data("hr_contract", a.schema_name, card, "kk")

    # the Russian print keeps its words
    assert ru["salary_words"] == "сто пятьдесят тысяч"
    assert ru["probation_months_words"] == "три"
    assert ru["probation"] =~ "марта 2026 года"

    # the Kazakh print: the salary, the probation count and the dates are Kazakh words
    assert kk["salary_words"] == "жүз елу мың"
    assert kk["probation_months_words"] == "үш"
    assert kk["probation"] == "2026 жылғы 15 наурыз - 2026 жылғы 15 маусым"
    assert kk["contract_date"] =~ ~r/^\d{4} жылғы \d{2} \S+$/

    # no Russian month word, no Russian year word and no Russian number word in a Kazakh value
    for key <- ~w(contract_date start_date end_date id_doc_issue_date probation salary_words
                  probation_months_words) do
      refute kk[key] =~
               ~r/(года|марта|июня|января|февраля|апреля|мая|июля|августа|сентября|октября|ноября|декабря|тысяч|сто|три)/u,
             key
    end

    conn = print(ctx, card, o, %{"lang" => "kk"})
    assert conn.status == 200, conn.resp_body
    text = docx_text(conn.resp_body)
    assert text =~ "2026 жылғы 15 наурыз"
    assert text =~ "жүз елу мың"
    assert text =~ kk["probation"]
    # the Russian column of the file is in every print: its words stay Russian
    assert text =~ ru["salary_words"]
  end

  test "P14: the print carries the requisites of the two parties and the two signatures", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)

    card =
      card!(a.schema_name, org, %{
        "registration_address" => "Invented Street 1",
        "residence_address" => "Invented Street 2"
      })

    contract!(ctx, card, org)

    ru = docx_text(print(ctx, card, o).resp_body)
    assert ru =~ "Работодатель:"
    assert ru =~ "Юридический адрес:"
    assert ru =~ "Адрес регистрации: Invented Street 1"
    assert ru =~ "Адрес проживания: Invented Street 2"
    assert ru =~ "Банковские реквизиты:"
    assert ru =~ "Работник: _________________ /"
    assert ru =~ "________________ /"
    refute ru =~ "{{"

    kk = docx_text(print(ctx, card, o, %{"lang" => "kk"}).resp_body)
    assert kk =~ "Жұмыс беруші:"
    assert kk =~ "Заңды мекен-жайы:"
    assert kk =~ "Тіркелген мекенжайы: Invented Street 1"
    assert kk =~ "Қызметкер: _________________ /"
    refute kk =~ "{{"
  end

  test "P15: a print from an ACTIVE tenant copy fills the placeholders of the new layout", ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)

    card =
      card!(a.schema_name, org, %{
        "registration_address" => "Invented Street 1",
        "residence_address" => "Invented Street 2"
      })

    contract!(ctx, card, org)

    for lang <- ["ru", "kk"] do
      {:ok, row} =
        Letflow.Documents.OfficialFormTemplates.copy_default(
          a.schema_name,
          "hr_contract",
          lang,
          o,
          "KZ"
        )

      {:ok, _} =
        Letflow.Documents.OfficialFormTemplates.activate(
          a.schema_name,
          row.id,
          %{reason_code: "go_live"},
          o
        )
    end

    ru = docx_text(print(ctx, card, o).resp_body)
    assert ru =~ "Адрес регистрации: Invented Street 1"
    assert ru =~ "Адрес проживания: Invented Street 2"
    assert ru =~ "Работник: _________________ /"
    refute ru =~ "{{"

    kk = docx_text(print(ctx, card, o, %{"lang" => "kk"}).resp_body)
    assert kk =~ "Тіркелген мекенжайы: Invented Street 1"
    assert kk =~ "Қызметкер: _________________ /"
    refute kk =~ "{{"
  end

  defp leave_days_in(conn),
    do:
      Regex.scan(
        ~r/(?:продолжительностью|ұзақтығы) (\d+) (?:календар|күнтізбелік)/u,
        docx_text(conn.resp_body)
      )

  defp leave_setting!(ctx, days) do
    {:ok, _} =
      Letflow.Identity.update_tenant_settings(ctx.a.tenant.slug, %{
        settings: %{"leave.days_per_year" => days}
      })
  end

  test "T-5358: both columns print the company's leave days, the country minimum when not set",
       ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)

    unset = card!(a.schema_name, org)
    contract!(ctx, unset, org)
    minimum = Integer.to_string(LeaveMovements.annual_days(a.schema_name))
    assert [[_, ^minimum], [_, ^minimum]] = leave_days_in(print(ctx, unset, o))

    leave_setting!(ctx, 28)
    org2 = org!(a.schema_name)
    signer!(ctx, org2)
    set = card!(a.schema_name, org2)
    # posted by the approval of the contract: the register row fixes the days
    draft =
      put!(
        a.schema_name,
        @contract,
        Map.merge(terms(org2), %{"employee_id" => set, "state" => "draft"})
      )

    assert {:ok, _} = Letflow.Modules.Hr.Hiring.approve_contract(a.schema_name, draft, o)
    assert [[_, "28"], [_, "28"]] = leave_days_in(print(ctx, set, o))

    # a changed setting does not change an approved contract
    leave_setting!(ctx, 35)
    assert [[_, "28"], [_, "28"]] = leave_days_in(print(ctx, set, o))
  end

  test "T-5358: the place of work is the typed one, else the company's address per column", ctx do
    %{a: a, o: o} = ctx

    # typed on the contract: both columns print it, and a typed full stop is not doubled
    org = org!(a.schema_name)
    signer!(ctx, org)
    typed = card!(a.schema_name, org)
    contract!(ctx, typed, org, %{"work_place" => "Invented Site 7."})
    text = docx_text(print(ctx, typed, o).resp_body)
    assert [_, _] = Regex.scan(~r/Invented Site 7\./, text)
    refute text =~ "Invented Site 7.."

    # nothing typed: the legal address of the company in the language of each column
    org2 = org!(a.schema_name)
    signer!(ctx, org2)
    opts = %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}

    {:ok, _} =
      Org.update_legal_entity(
        a.schema_name,
        org2.company["record_id"],
        %{
          "legal_address" => "Invented Single 1",
          "legal_address_kk" => "Invented KK 2.",
          "legal_address_ru" => "Invented RU 3"
        },
        opts
      )

    untyped = card!(a.schema_name, org2)
    contract!(ctx, untyped, org2, %{"work_place" => ""})

    for {lang, address} <- [{"ru", "Invented RU 3"}, {"kk", "Invented KK 2"}] do
      {:ok, _form, data} = CardPrint.data("hr_contract", a.schema_name, untyped, lang)
      assert data["work_place"] == address
    end

    text = docx_text(print(ctx, untyped, o).resp_body)
    assert text =~ ~r/Жұмыс орны:\s*Invented KK 2\./u
    assert text =~ ~r/Место работы:\s*Invented RU 3\./u
    refute text =~ "Invented KK 2.."
  end

  @tag :tmp_dir
  test "T-5358: a company copy with legal wording is outdated; the shipped contract prints",
       ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org)
    contract!(ctx, card, org)

    # a copy made from the old standard form took its wording from `legal.*` names
    old = two_columns([{"{{legal.title.kk}}", "{{legal.title.ru}}"}])

    assert {:error, refusals} = Letflow.Documents.FormTemplate.check("hr_contract", old)
    assert Enum.any?(refusals, &(&1.code == :outdated_wording))

    # it was activated before this change: stored raw, as the earlier release left it
    now = DateTime.utc_now()

    Repo.insert!(
      %Letflow.Documents.OfficialFormTemplate{
        id: Ecto.UUID.generate(),
        tenant_id: a.tenant_id,
        form_id: "hr_contract",
        locale: "ru",
        version_no: 1,
        status: "active",
        content: old,
        byte_size: byte_size(old),
        sha256: Base.encode16(:crypto.hash(:sha256, old), case: :lower),
        summary: %{},
        created_by: o,
        activated_by: o,
        activated_at: now,
        inserted_at: now,
        updated_at: now
      },
      prefix: a.schema_name
    )

    conn = print(ctx, card, o)
    assert conn.status == 200, conn.resp_body
    assert get_resp_header(conn, "x-letflow-own-template") == ["outdated"]
    text = docx_text(conn.resp_body)
    assert text =~ "ПРЕДМЕТ ДОГОВОРА"
    assert text =~ "заработная плата Работника составляет 150000"
    refute text =~ "{{"

    assert Letflow.Documents.OfficialFormTemplates.own_state(a.schema_name, "hr_contract", "ru") ==
             :outdated
  end

  # A two-column document of the company's own (a Word table), made of MADE-UP text: each name
  # in Kazakh in the left column and in Russian in the right one.
  defp two_columns(rows) do
    cell = fn text -> "<w:tc><w:p><w:r><w:t>#{text}</w:t></w:r></w:p></w:tc>" end

    table =
      Enum.map_join(rows, fn {left, right} ->
        "<w:tr>" <> cell.(left) <> cell.(right) <> "</w:tr>"
      end)

    D.valid("hr_contract")
    |> D.edit("word/document.xml", fn _ ->
      ~s(<w:document #{D.namespaces()}><w:body><w:tbl>#{table}</w:tbl><w:p/></w:body></w:document>)
    end)
    |> D.zip()
  end

  defp documents_call(t, path, user_id, body) do
    conn(:post, path)
    |> Map.put(:body_params, body)
    |> Map.put(:query_params, %{})
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: ["TENANT_ADMIN"]})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t5344-trace")
    |> Letflow.Routers.Documents.call(Letflow.Routers.Documents.init([]))
  end

  # Upload and activate through the routes; returns the upload answer.
  defp own_template!(ctx, form, bytes, tmp) do
    path = Path.join(tmp, "#{form}.docx")
    File.write!(path, bytes)

    file = %Plug.Upload{
      path: path,
      filename: "own.docx",
      content_type: "application/octet-stream"
    }

    conn =
      documents_call(ctx.a, "/official-form-templates", ctx.stranger, %{
        "form" => form,
        "locale" => "default",
        "file" => file
      })

    assert conn.status == 201, conn.resp_body
    answer = body_of(conn)

    active =
      documents_call(
        ctx.a,
        "/official-form-templates/#{answer["id"]}/activate",
        ctx.stranger,
        %{"reason_code" => "go_live"}
      )

    assert active.status == 200, active.resp_body
    answer
  end

  # The texts of the table cells of a printed `.docx`, row by row.
  defp table_cells(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {name, _} -> name == ~c"word/document.xml" end)

    for [row] <- Regex.scan(~r/<w:tr[ >].*?<\/w:tr>|<w:tr>.*?<\/w:tr>/s, xml) do
      for [cell] <- Regex.scan(~r/<w:tc>.*?<\/w:tc>/s, row) do
        ~r/<w:t(?: [^>]*)?>([^<]*)<\/w:t>/
        |> Regex.scan(cell)
        |> Enum.map_join(&List.last/1)
      end
    end
  end

  @tag :tmp_dir
  test "T-5344: a company's own two-column contract template prints both languages", ctx do
    %{a: a, o: o, tmp_dir: tmp} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org)
    contract!(ctx, card, org)

    bytes =
      two_columns([
        {"Жалақы: {{salary_words.kk}}", "Оклад: {{salary_words.ru}}"},
        {"Шарт түрі: {{kind.kk}}", "Вид договора: {{kind.ru}}"},
        {"{{employee.kk}}", "{{employee.ru}}"},
        {"{{made_up_name}}", "{{salary}}"}
      ])

    answer = own_template!(ctx, "hr_contract", bytes, tmp)
    assert [%{"code" => "unknown_name", "name" => "made_up_name"}] = answer["summary"]["warnings"]

    conn = print(ctx, card, o, %{"lang" => "ru"})
    assert conn.status == 200, conn.resp_body
    assert get_resp_header(conn, "x-letflow-own-template") == ["usable"]

    assert [
             ["Жалақы: " <> words_kk, "Оклад: сто пятьдесят тысяч"],
             ["Шарт түрі: " <> kind_kk, "Вид договора: " <> kind_ru],
             [employee_kk, employee_ru],
             ["", "150000"]
           ] = table_cells(conn.resp_body)

    assert words_kk =~ "мың"
    assert kind_kk != "" and kind_ru != "" and kind_kk != kind_ru
    assert employee_kk =~ "Testov" and employee_ru =~ "Testov"
  end

  @tag :tmp_dir
  test "T-5344: a second form (the hiring application) takes any template too", ctx do
    %{a: a, o: o, tmp_dir: tmp} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org)

    own_template!(
      ctx,
      "hr_app_hire",
      two_columns([{"Өтініш: {{employee.kk}}", "Заявление: {{employee.ru}}"}]),
      tmp
    )

    conn = print(ctx, card, o, %{"form" => "hr_app_hire", "lang" => "kk"})
    assert conn.status == 200, conn.resp_body
    assert [["Өтініш: " <> kk, "Заявление: " <> ru]] = table_cells(conn.resp_body)
    assert kk =~ "Testov" and ru =~ "Testov"
  end

  @tag :tmp_dir
  test "T-5344: a date of the hiring application is Kazakh under .kk and Russian under .ru",
       ctx do
    %{a: a, o: o, tmp_dir: tmp} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org)

    put!(a.schema_name, "hr_hiring_application", %{
      "employee_id" => card,
      "wished_start_date" => "2026-03-15",
      "application_date" => "2026-03-01",
      "state" => "draft"
    })

    own_template!(
      ctx,
      "hr_app_hire",
      two_columns([{"{{start_date.kk}}", "{{start_date.ru}}"}, {"{{start_date}}", ""}]),
      tmp
    )

    conn = print(ctx, card, o, %{"form" => "hr_app_hire", "lang" => "kk"})
    assert conn.status == 200, conn.resp_body

    assert [["2026 жылғы 15 наурыз", "15 марта 2026 года"], ["15 марта 2026 года", ""]] =
             table_cells(conn.resp_body)
  end

  @tag :tmp_dir
  test "T-5344: the hiring order writes its dates and salary words in the asked language", ctx do
    %{a: a, o: o, tmp_dir: tmp} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org)
    id = approved_hiring!(ctx, card, org)

    own_template!(
      ctx,
      "hr_order_hire",
      two_columns([
        {"{{start_date.kk}}", "{{start_date.ru}}"},
        {"{{salary_words.kk}}", "{{salary_words.ru}}"},
        {"{{probation.kk}}", "{{probation.ru}}"},
        {"{{salary_words}}", "{{start_date}}"}
      ]),
      tmp
    )

    conn = hr_call(a, :post, "/orders/#{id}/print", o, %{}, %{"format" => "docx", "lang" => "kk"})
    assert conn.status == 200, conn.resp_body

    assert [
             [start_kk, start_ru],
             [words_kk, "сто пятьдесят тысяч"],
             [probation_kk, probation_ru],
             ["сто пятьдесят тысяч", plain_start]
           ] = table_cells(conn.resp_body)

    assert start_kk =~ "жылғы" and start_ru =~ "года" and plain_start == start_ru
    assert words_kk =~ "мың"
    assert probation_kk =~ "жылғы" and probation_ru =~ "года"
  end

  @company_facts %{
    "legal_address" => "Invented city, Company street 1",
    "bank_name" => "Company Bank",
    "bank_account" => "KZCOMPANY000000000",
    "contact_email" => "office@example.test"
  }
  @employee_facts %{
    "personal_email" => "person@example.test",
    "bank_name" => "Person Bank",
    "bank_account" => "KZPERSON0000000000",
    "residence_address" => "Invented Street 9"
  }
  @fact_names ~w(company_legal_address company_bank_name company_bank_account company_email
                 employee_personal_email employee_bank_name employee_bank_account
                 employee_residence_address term_words renewal_start_date renewal_end_date
                 probation_months probation_months_words)

  defp company_facts!(schema, org) do
    opts = %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}
    {:ok, _} = Org.update_legal_entity(schema, org.company["record_id"], @company_facts, opts)
  end

  defp fact_rows,
    do: Enum.map(@fact_names, fn n -> {"{{#{n}.kk}}", "{{#{n}.ru}}"} end)

  defp facts_by_name(conn), do: Map.new(Enum.zip(@fact_names, table_cells(conn.resp_body)))

  @tag :tmp_dir
  test "T-5357: an own contract template prints every new fact in both languages", ctx do
    %{a: a, o: o, tmp_dir: tmp} = ctx
    org = org!(a.schema_name)
    company_facts!(a.schema_name, org)
    signer!(ctx, org)
    card = card!(a.schema_name, org, @employee_facts)

    contract!(ctx, card, org, %{
      "kind" => "fixed_term",
      "start_date" => "2026-03-15",
      "end_date" => "2027-03-14"
    })

    answer = own_template!(ctx, "hr_contract", two_columns(fact_rows()), tmp)
    assert answer["summary"]["warnings"] == []

    conn = print(ctx, card, o, %{"lang" => "ru"})
    assert conn.status == 200, conn.resp_body
    facts = facts_by_name(conn)

    for {name, value} <- [
          {"company_legal_address", @company_facts["legal_address"]},
          {"company_bank_name", "Company Bank"},
          {"company_bank_account", "KZCOMPANY000000000"},
          {"company_email", "office@example.test"},
          {"employee_personal_email", "person@example.test"},
          {"employee_bank_name", "Person Bank"},
          {"employee_bank_account", "KZPERSON0000000000"},
          {"employee_residence_address", "Invented Street 9"}
        ],
        do: assert(facts[name] == [value, value], name)

    assert ["бір жыл", "один год"] = facts["term_words"]
    assert ["2027 жылғы 15 наурыз", "15 марта 2027 года"] = facts["renewal_start_date"]
    assert ["2028 жылғы 14 наурыз", "14 марта 2028 года"] = facts["renewal_end_date"]
    assert ["3", "3"] = facts["probation_months"]
    assert [words_kk, words_ru] = facts["probation_months_words"]
    assert words_kk =~ "үш" and words_ru =~ "три"
  end

  test "T-5357: the standard contract prints the requisites, the term and the first renewal",
       ctx do
    %{a: a, o: o} = ctx
    org = org!(a.schema_name)
    company_facts!(a.schema_name, org)
    signer!(ctx, org)
    card = card!(a.schema_name, org, @employee_facts)

    contract!(ctx, card, org, %{
      "kind" => "fixed_term",
      "start_date" => "2026-03-15",
      "end_date" => "2027-03-14"
    })

    ru = print(ctx, card, o)
    assert ru.status == 200, ru.resp_body
    text = docx_text(ru.resp_body)

    assert text =~ "Юридический адрес: "
    assert text =~ @company_facts["legal_address"]
    assert text =~ "Расчетный счет: KZCOMPANY000000000, Company Bank"
    assert text =~ "office@example.test"
    assert text =~ "person@example.test"
    assert text =~ "KZPERSON0000000000, Person Bank"
    assert text =~ "заключается сроком на один год и вступает в силу 15 марта 2026 года."
    assert text =~ "то есть на срок с 15 марта 2027 года по 14 марта 2028 года."
    # the second sentence of the renewals carries the same dates as the data of the print
    {:ok, _form, data} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    assert text =~ data["renewal_2_clause"] |> String.replace(~r/[\s\x{A0}]+/u, " ")

    kk = print(ctx, card, o, %{"lang" => "kk"})
    assert kk.status == 200, kk.resp_body
    kk_text = docx_text(kk.resp_body)

    assert kk_text =~ "бір жыл мерзімге жасалады"
    assert kk_text =~ "2027 жылғы 15 наурыз"
    assert kk_text =~ "2028 жылғы 14 наурыз"
    assert kk_text =~ "KZCOMPANY000000000, Company Bank"
    assert kk_text =~ "KZPERSON0000000000, Person Bank"
  end

  test "T-5357: clause 6.1 states a number only where the year word agrees; one requisite of two prints alone",
       ctx do
    %{a: a} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org, %{"bank_name" => "Person Bank"})

    %{row: row} =
      contract!(ctx, card, org, %{
        "kind" => "fixed_term",
        "start_date" => "2026-03-15",
        "end_date" => "2028-03-14"
      })

    {:ok, _form, ru} = CardPrint.data("hr_contract", a.schema_name, card, "ru")
    {:ok, _form, kk} = CardPrint.data("hr_contract", a.schema_name, card, "kk")
    # "2 год" is not Russian
    assert {ru["term_length"], kk["term_length"]} == {"", "2"}
    assert ru["employee_bank"] == "Person Bank"

    rewrite!(a.schema_name, @register, row, %{"end_date" => "2026-09-14"})
    {:ok, _form, half} = CardPrint.data("hr_contract", a.schema_name, card, "kk")
    assert half["term_length"] == ""
  end

  @tag :tmp_dir
  test "T-5357: empty facts print empty, never a made-up text", ctx do
    %{a: a, o: o, tmp_dir: tmp} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org)
    contract_without_probation!(ctx, card, org, %{})
    own_template!(ctx, "hr_contract", two_columns(fact_rows()), tmp)

    conn = print(ctx, card, o, %{"lang" => "ru"})
    assert conn.status == 200, conn.resp_body
    facts = facts_by_name(conn)
    # T-5528: in this contract the company's empty address is a line to fill in, not nothing.
    assert facts["company_legal_address"] == ["____________", "____________"]

    assert Enum.all?(@fact_names -- ["company_legal_address"], &(facts[&1] == ["", ""])),
           inspect(facts)
  end

  # The working calendar builds no company fact itself: they reach its own template by the one
  # shared path of every form (the company is found by the `org_bin` of the data), for the data of
  # the asked language and for the `.kk` / `.ru` rebuild.
  @tag :tmp_dir
  test "T-5357: a form that builds no company fact prints them by the company's BIN", ctx do
    %{a: a, o: o, tmp_dir: tmp} = ctx
    org = org!(a.schema_name)

    own_template!(
      ctx,
      "hr_working_calendar",
      two_columns([
        {"{{company_legal_address}}", "{{company_bank_name}}"},
        {"{{company_bank_account}}", "{{company_email}}"},
        {"{{company_bank_name.kk}}", "{{company_bank_account.ru}}"}
      ]),
      tmp
    )

    print = fn ->
      conn =
        hr_call(a, :get, "/working-calendar/print-empty", o, %{}, %{
          "year" => "2026",
          "format" => "docx"
        })

      assert conn.status == 200, conn.resp_body
      assert get_resp_header(conn, "x-letflow-own-template") == ["usable"]
      table_cells(conn.resp_body)
    end

    # a company without requisites prints empty
    assert [["", ""], ["", ""], ["", ""]] = print.()

    company_facts!(a.schema_name, org)

    address = @company_facts["legal_address"]

    assert print.() == [
             [address, "Company Bank"],
             ["KZCOMPANY000000000", "office@example.test"],
             ["Company Bank", "KZCOMPANY000000000"]
           ]

    # a BIN no company of the tenant has adds nothing
    assert {:ok, bin} =
             Letflow.Documents.OfficialFormTemplates.print_docx(
               a.schema_name,
               "hr_working_calendar",
               %{"org_bin" => "999999999999"},
               "ru"
             )

    assert [["", ""], ["", ""], ["", ""]] = table_cells(bin)
  end

  # A form whose data code builds no company fact: the plain name takes the language of the print.
  @tag :tmp_dir
  test "T-5364: a form of no HR data code prints the country in the language of the print", ctx do
    %{a: a, tmp_dir: tmp} = ctx
    org = org!(a.schema_name)
    opts = %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}

    {:ok, _} =
      Org.update_legal_entity(
        a.schema_name,
        org.company["record_id"],
        %{"country" => "KZ"},
        opts
      )

    own_template!(
      ctx,
      "hr_working_calendar",
      two_columns([{"{{company_country}}", "{{company_country.kk}}"}]),
      tmp
    )

    print = fn lang ->
      assert {:ok, bin} =
               Letflow.Documents.OfficialFormTemplates.print_docx(
                 a.schema_name,
                 "hr_working_calendar",
                 %{"org_bin" => org.company["bin"]},
                 lang,
                 localize: fn _ -> %{"org_bin" => org.company["bin"]} end
               )

      [[plain, kazakh]] = table_cells(bin)
      {plain, kazakh}
    end

    {russian, _} = print.("ru")
    {plain, kazakh} = print.("kk")
    assert plain == kazakh
    assert kazakh != russian
  end

  @tag :tmp_dir
  test "T-5357: an order print shows the personal facts to the card reader only", ctx do
    %{a: a, o: o, director: director, stranger: stranger, tmp_dir: tmp} = ctx
    org = org!(a.schema_name)
    company_facts!(a.schema_name, org)
    signer!(ctx, org)
    card = card!(a.schema_name, org, @employee_facts)
    id = approved_hiring!(ctx, card, org)

    own_template!(
      ctx,
      "hr_order_hire",
      two_columns([
        {"{{company_bank_name}}", "{{employee_bank_account}}"},
        {"{{employee_personal_email}}", "{{employee_residence_address}}"}
      ]),
      tmp
    )

    # the director of the company reads no card: the company facts print, the personal ones do not
    conn =
      hr_call(a, :post, "/orders-for-signature/#{id}/print", director, %{}, %{"format" => "docx"})

    assert conn.status == 200, conn.resp_body
    assert [["Company Bank", ""], ["", ""]] = table_cells(conn.resp_body)

    for path <- ["/orders/#{id}/print", "/employees/#{card}/print"],
        who <- [director, stranger] do
      method = if String.starts_with?(path, "/orders"), do: :post, else: :get

      refused =
        hr_call(a, method, path, who, %{}, %{"format" => "docx", "form" => "hr_contract"})

      assert refused.status == 403, "#{path}: #{refused.status}"
    end

    conn = hr_call(a, :post, "/orders/#{id}/print", o, %{}, %{"format" => "docx"})
    assert conn.status == 200, conn.resp_body

    assert [
             ["Company Bank", "KZPERSON0000000000"],
             ["person@example.test", "Invented Street 9"]
           ] = table_cells(conn.resp_body)
  end

  # --- T-5364: one name per fact, the new fields, every offered name fills --------------------

  @t5364_company %{
    "name_kk" => "Ойдан алынған компания ЖШС",
    "name_ru" => "ТОО Выдуманная компания",
    "country" => "KZ",
    "post_code" => "050000",
    "legal_address" => "Invented city, Company street 1",
    "legal_address_kk" => "Ойдан алынған қала, 1",
    "legal_address_ru" => "Выдуманный город, 1",
    "bank_name" => "Company Bank",
    "bank_bik" => "COMPKZKA",
    "bank_account" => "KZCOMPANY000000000",
    "contact_email" => "office@example.test"
  }

  @t5364_card %{
    "personal_email" => "person@example.test",
    "bank_name" => "Person Bank",
    "bank_bik" => "PERSKZKA",
    "bank_account" => "KZPERSON0000000000",
    "residence_address" => "Invented Street 9",
    "registration_address" => "Invented Street 1",
    "citizenship" => "KZ",
    "id_doc_kind" => "identity_card",
    "id_doc_number" => "000000000",
    "id_doc_issuer" => "Invented office",
    "id_doc_issue_date" => "2020-01-10"
  }

  @older ~w(employer employer_position employee_position employer_address employer_bank
            employer_email employee_email employee_bank residence_address term_length
            renewal_range)

  defp offered_names do
    {:ok, %{groups: groups}} = FormTemplate.Fields.catalog("hr_contract")
    for g <- groups, e <- g.entries, do: e.name
  end

  defp full_contract!(ctx, company_values, card_values) do
    org = org!(ctx.a.schema_name)

    opts = %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}

    {:ok, _} =
      Org.update_legal_entity(ctx.a.schema_name, org.company["record_id"], company_values, opts)

    mark_position!(ctx.a.schema_name, org, %{"materially_liable" => true})
    signer!(ctx, org)
    card = card!(ctx.a.schema_name, org, card_values)

    # Saved through the route: the posting copies the position's material liability mark.
    save_contract!(ctx, card, org, %{
      "kind" => "fixed_term",
      "start_date" => "2026-03-15",
      "end_date" => "2027-03-14",
      "conclusion_place" => "Almaty"
    })

    card
  end

  @tag :tmp_dir
  test "T-5364: an own template finds a value for every offered name; older names fill unlisted",
       ctx do
    %{o: o, tmp_dir: tmp} = ctx
    card = full_contract!(ctx, @t5364_company, @t5364_card)

    offered = offered_names()

    for name <- ~w(company_country company_post_code company_bank_bik employee_bank_bik
                   renewal2_start_date renewal2_end_date term_words) do
      assert name in offered
    end

    for name <- @older, do: refute(name in offered, name)

    names = offered ++ @older
    rows = Enum.map(names, &{"{{#{&1}}}", "{{#{&1}.kk}}"})
    answer = own_template!(ctx, "hr_contract", two_columns(rows), tmp)
    assert answer["summary"]["warnings"] == []

    conn = print(ctx, card, o, %{"lang" => "ru"})
    assert conn.status == 200, conn.resp_body
    cells = Map.new(Enum.zip(names, table_cells(conn.resp_body)))

    empty = for {name, [a, b]} <- cells, a == "" or b == "", do: name
    assert empty == []

    for {name, [value, _]} <- cells, do: refute(value =~ "{{", name)

    # the plain name prints the single value, `.kk` the Kazakh one
    assert [name, "Ойдан алынған компания ЖШС"] = cells["org_name"]
    assert name =~ "Company "

    assert cells["company_legal_address"] ==
             ["Invented city, Company street 1", "Ойдан алынған қала, 1"]

    assert cells["employer_address"] == cells["company_legal_address"]
    assert [country_ru, country_kk] = cells["company_country"]
    assert country_ru != "KZ" and country_kk != "KZ"
    assert cells["company_post_code"] == ["050000", "050000"]
    assert cells["company_bank_bik"] == ["COMPKZKA", "COMPKZKA"]
    assert cells["employee_bank_bik"] == ["PERSKZKA", "PERSKZKA"]
    assert hd(cells["employer_bank"]) =~ "COMPKZKA"
    assert hd(cells["employee_bank"]) =~ "PERSKZKA"
    assert ["14 марта 2029 года", _] = cells["renewal2_end_date"]
    assert ["15 марта 2028 года", "2028 жылғы 15 наурыз"] = cells["renewal2_start_date"]
  end

  @tag :tmp_dir
  test "T-5364: a language without its own name or address prints the single value", ctx do
    %{o: o, tmp_dir: tmp} = ctx

    company = Map.drop(@t5364_company, ~w(name_kk name_ru legal_address_kk legal_address_ru))
    card = full_contract!(ctx, company, @t5364_card)

    rows = [
      {"{{org_name.kk}}", "{{org_name.ru}}"},
      {"{{company_legal_address.kk}}", "{{company_legal_address.ru}}"}
    ]

    own_template!(ctx, "hr_contract", two_columns(rows), tmp)
    conn = print(ctx, card, o, %{"lang" => "ru"})
    assert conn.status == 200, conn.resp_body

    assert [[name, name], [address, address]] = table_cells(conn.resp_body)
    assert name =~ "Company "
    assert address == "Invented city, Company street 1"
  end

  # --- T-5367: the names of a position per language and the material liability mark -------------

  @position_marks ~w(position material_liability)

  defp position_rows,
    do: Enum.map(@position_marks, fn n -> {"{{#{n}.kk}}", "{{#{n}.ru}}"} end)

  defp mark_position!(schema, org, changes) do
    opts = %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}
    {:ok, _} = Org.update_position(schema, org.position["record_id"], changes, opts)
  end

  defp save_contract!(ctx, card, org, extra \\ %{}) do
    body =
      terms(org, extra)
      |> Map.drop(["probation_reason"])

    conn = hr_call(ctx.a, :post, "/employees/#{card}/contracts", ctx.o, body)
    assert conn.status in [200, 201], conn.resp_body
    body_of(conn)["register_row_id"]
  end

  defp register_mark(ctx, row),
    do: values(ctx.a.schema_name, @register, row)["materially_liable"]

  defp position_cells(ctx, card, lang) do
    conn = print(ctx, card, ctx.o, %{"lang" => lang})
    assert conn.status == 200, conn.resp_body
    table_cells(conn.resp_body)
  end

  @marked_ru "Должность Инженер является материально-ответственным лицом."
  @marked_kk "Инженер-қазақ лауазымы материалдық-жауапты тұлға болып табылады."

  @tag :tmp_dir
  test "T-5367: a marked position prints its name and the owner's sentence per language", ctx do
    %{a: a, tmp_dir: tmp} = ctx
    org = org!(a.schema_name)

    mark_position!(a.schema_name, org, %{
      "name_kk" => "Инженер-қазақ",
      "name_ru" => "Инженер",
      "materially_liable" => true
    })

    signer!(ctx, org)
    card = card!(a.schema_name, org)
    row = save_contract!(ctx, card, org)
    assert register_mark(ctx, row) == true

    answer = own_template!(ctx, "hr_contract", two_columns(position_rows()), tmp)
    assert answer["summary"]["warnings"] == []

    expected = [["Инженер-қазақ", "Инженер"], [@marked_kk, @marked_ru]]
    assert position_cells(ctx, card, "ru") == expected
    assert position_cells(ctx, card, "kk") == expected

    # A later change of the position does not rewrite the signed contract, also when the same
    # contract is saved again.
    mark_position!(a.schema_name, org, %{"materially_liable" => false})
    assert save_contract!(ctx, card, org) == row
    assert register_mark(ctx, row) == true
    assert position_cells(ctx, card, "ru") == expected
  end

  @tag :tmp_dir
  test "T-5367: without names and without the mark the existing name prints and no sentence",
       ctx do
    %{a: a, tmp_dir: tmp} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org)
    row = save_contract!(ctx, card, org)
    assert register_mark(ctx, row) == nil

    own_template!(ctx, "hr_contract", two_columns(position_rows()), tmp)
    name = org.position["name"]
    assert position_cells(ctx, card, "ru") == [[name, name], ["", ""]]

    # a mark set after the contract was posted does not reach it
    mark_position!(a.schema_name, org, %{"materially_liable" => true, "name_ru" => "  "})
    assert save_contract!(ctx, card, org) == row
    assert position_cells(ctx, card, "kk") == [[name, name], ["", ""]]

    # a new position is a new term: its mark is read when it is posted
    other = other_unit!(a.schema_name, org)

    mark_position!(a.schema_name, %{position: other.position}, %{
      "materially_liable" => true,
      "name_kk" => "Басқа лауазым"
    })

    moved = %{
      "position_id" => other.position["record_id"],
      "unit_id" => other.unit["record_id"]
    }

    assert save_contract!(ctx, card, org, moved) == row
    assert register_mark(ctx, row) == true

    assert [[_, ru_name], [kk_sentence, ru_sentence]] = position_cells(ctx, card, "ru")
    assert ru_name == other.position["name"]
    assert ru_sentence == "Должность #{ru_name} является материально-ответственным лицом."

    assert kk_sentence ==
             "Басқа лауазым лауазымы материалдық-жауапты тұлға болып табылады."
  end

  @tag :tmp_dir
  test "T-5367: the approval stores the mark; the hiring order prints the names per language",
       ctx do
    %{a: a, o: o, tmp_dir: tmp} = ctx
    org = org!(a.schema_name)

    mark_position!(a.schema_name, org, %{
      "name_kk" => "Инженер-қазақ",
      "materially_liable" => true
    })

    signer!(ctx, org)
    card = card!(a.schema_name, org)

    contract =
      put!(
        a.schema_name,
        @contract,
        Map.merge(terms(org), %{"employee_id" => card, "state" => "draft"})
      )

    assert {:ok, %{"register_row_id" => row}} =
             Hr.Hiring.approve_contract(a.schema_name, contract, Ecto.UUID.generate())

    assert register_mark(ctx, row) == true

    own_template!(
      ctx,
      "hr_order_hire",
      two_columns([{"{{position.kk}}", "{{position.ru}}"}]),
      tmp
    )

    hired = org!(a.schema_name)
    mark_position!(a.schema_name, hired, %{"name_kk" => "Инженер-қазақ"})
    signer!(ctx, hired)
    id = approved_hiring!(ctx, card!(a.schema_name, hired, %{"iin" => "210987654321"}), hired)
    conn = hr_call(a, :post, "/orders/#{id}/print", o, %{}, %{"format" => "docx"})
    assert conn.status == 200, conn.resp_body
    assert table_cells(conn.resp_body) == [["Инженер-қазақ", hired.position["name"]]]
  end

  # T-5528: the city of the contract comes from the company details, in the language of the
  # column. The place typed on the contract wins; the plain name `place` keeps its own meaning
  # (the place typed on the contract) for the orders and for a company's own copy.
  @tag :tmp_dir
  test "T-5528: the city of the contract is the company's, in the language of the column", ctx do
    %{a: a, o: o, tmp_dir: tmp} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org)

    {:ok, _} =
      Org.update_legal_entity(
        a.schema_name,
        org.company["record_id"],
        %{
          "contract_place_kk" => "Ойдан алынған қала",
          "contract_place_ru" => "Выдуманный город"
        },
        %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}
      )

    # a contract that names no place: the city of the company, in the language of the column
    %{row: row} = contract!(ctx, card, org, %{"conclusion_place" => ""})

    for {lang, city} <- [{"ru", "Выдуманный город"}, {"kk", "Ойдан алынған қала"}] do
      {:ok, _form, data} = CardPrint.data("hr_contract", a.schema_name, card, lang)
      assert data["localized"][lang]["place"] == city
      # the plain name keeps its own meaning: the place typed on the contract, and nothing else
      assert data["place"] == ""
    end

    # the printed header: the Kazakh cell carries the Kazakh city, the Russian cell the Russian one
    conn = print(ctx, card, o, %{"lang" => "kk"})
    assert conn.status == 200, conn.resp_body

    assert ["Ойдан алынған қала", _kk_date, "Выдуманный город", _ru_date] =
             header_cells(conn.resp_body)

    # a place typed on the contract prints in both columns, as typed
    rewrite!(a.schema_name, @register, row, %{"conclusion_place" => "Ойдан алынған орны"})

    for lang <- ["ru", "kk"] do
      {:ok, _form, data} = CardPrint.data("hr_contract", a.schema_name, card, lang)
      assert data["place"] == "Ойдан алынған орны"
      assert data["localized"][lang]["place"] == "Ойдан алынған орны"
    end

    conn = print(ctx, card, o, %{"lang" => "kk"})
    assert conn.status == 200, conn.resp_body

    assert ["Ойдан алынған орны", _kk_date, "Ойдан алынған орны", _ru_date] =
             header_cells(conn.resp_body)

    # a company's own copy: the plain name prints the place typed on the contract, the
    # per-language names print the city of the company in the language of the column
    rewrite!(a.schema_name, @register, row, %{"conclusion_place" => ""})

    own_template!(
      ctx,
      "hr_contract",
      two_columns([{"{{place}}", "{{place.kk}}"}, {"{{place.ru}}", "{{place}}"}]),
      tmp
    )

    conn = print(ctx, card, o, %{"lang" => "ru"})
    assert conn.status == 200, conn.resp_body

    # the plain name prints the place typed on the contract, which this row names none of: the
    # write-in line of an unset field; the per-language names print the city of the company
    assert [[blank, "Ойдан алынған қала"], ["Выдуманный город", blank]] =
             table_cells(conn.resp_body)

    assert blank == "____________"
  end

  # T-5528: `{{place}}` still fills the order of the hiring: the name keeps its own meaning.
  @tag :tmp_dir
  test "T-5528: the plain name `place` still fills the order", ctx do
    %{a: a, o: o, tmp_dir: tmp} = ctx
    org = org!(a.schema_name)
    signer!(ctx, org)
    card = card!(a.schema_name, org)

    own_template!(ctx, "hr_order_hire", two_columns([{"{{place}}", "{{place}}"}]), tmp)

    id = approved_hiring!(ctx, card, org)
    conn = hr_call(a, :post, "/orders/#{id}/print", o, %{}, %{"format" => "docx"})
    assert conn.status == 200, conn.resp_body
    assert table_cells(conn.resp_body) == [["Almaty", "Almaty"]]
  end

  # The four cells of the header row of the title table of the printed contract: the place and
  # the date of the Kazakh column, then the place and the date of the Russian one.
  defp header_cells(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {name, _} -> name == ~c"word/document.xml" end)

    table =
      ~r/<w:tbl>.*?<\/w:tbl>/s
      |> Regex.scan(xml)
      |> Enum.map(&hd/1)
      |> Enum.find(&(text_of(&1) =~ "ЕҢБЕК ШАРТЫ"))

    [_titles, header] = ~r/<w:tr[ >].*?<\/w:tr>/s |> Regex.scan(table) |> Enum.map(&hd/1)

    ~r/<w:tc>.*?<\/w:tc>/s
    |> Regex.scan(header)
    |> Enum.map(&hd/1)
    |> Enum.map(&text_of/1)
  end

  defp text_of(xml) do
    ~r/<w:t(?: [^>]*)?>([^<]*)<\/w:t>/
    |> Regex.scan(xml, capture: :all_but_first)
    |> Enum.map_join(&hd/1)
  end
end

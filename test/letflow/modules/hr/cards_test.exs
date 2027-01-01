Code.require_file("../org/org_fixture.exs", __DIR__)

defmodule Letflow.Modules.Hr.CardsTest do
  @moduledoc """
  T-4406 (HR slice H1, build task B3; design `docs/bp/hr/h1-module-shell.md` 4.1, 4.2): the employee
  card, create, list and read through the three `:HrAccess` routes.

  Tests: C-1 create writes the org employee and the card, 201; C-2 the answer and a read carry the
  personnel number, unit and the card fields; C-3 a refusal of the org side (unknown unit, taken
  code) writes no card and no employee; C-4 field refusals (required, enum, IIN, dates, unknown key,
  size) write nothing; C-5 a repeated full name is a warning, not a refusal; C-6 list filters and
  paging; C-7 a caller without `:HrAccess` (the tenant administrator included) gets 403 and an
  unknown or foreign id is 404; C-8 another tenant never reads the card (INV-10); C-9 the audit line
  carries field names, never values; C-10 the generic read route hides the type.

  T-4407 (HR slice H1, build task B4; design 4.2, 4.3) adds the change of a card and its change
  log: U-1 the change is written and the org employee's `full_name` follows the name parts (A-30);
  U-2 the history shows one row per changed field (who, when, field, old value, new value) and the
  create is the baseline, not a row; U-3 the audit line of the change names the changed fields,
  never the values; U-4 the refusals (a key that is not a card field, an enum, a dismissed card, an
  unknown id) write nothing; U-5 a caller without `:HrAccess` gets 403 and another tenant's card
  is 404 (INV-10); U-6 a change with no new value writes nothing and the history of an unknown id
  is 404; U-7 the answer of a change carries the same `same_full_name` warning as the answer of a
  create, and the card that is changed is not "another card"; U-8 the log names every field of the
  card, the ticks of the tax-deduction statement (the merged H3 slice) too.

  T-4434 (HR slice H3, build task B5) adds the tax-deduction ticks of the card: D-1 the nine ticks
  and the date of the statement are written and read back; D-2 a refusal (a tick that is not a
  boolean, a date that is not an ISO date, a date in the future, an unknown key, a body that is not
  a JSON object) writes nothing over the statement on the card; D-3 the body is the statement (a
  tick it does not carry is unticked, the date it does not carry is cleared); D-4 no `:HrAccess` is
  403 and an unknown or foreign id is 404 (INV-10); D-5 the change log shows the ticks and the
  audit line carries their names, never their values; D-6 a dismissed card is read-only.

  `async: false`: tenant provisioning switches the sandbox to `:auto`. Invented people only (D-261).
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
  alias Letflow.Entities.Record.Latest
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.OrgFixture
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4406-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4406-b")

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

    {:ok, a: a, b: b, officer: officer, unit: OrgFixture.unit_id!(a.schema_name, "U-A")}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4406 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4406-install-trace")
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
        trace_id: "t4406-grant-trace"
      })
  end

  defp hr(t, method, path, roles, body \\ %{}, user_id \\ Ecto.UUID.generate()) do
    conn(method, path)
    |> Map.put(:body_params, if(method == :get, do: %{}, else: body))
    |> Map.put(:query_string, if(method == :get, do: URI.encode_query(body), else: ""))
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4406-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp as_officer(ctx, method, path, body \\ %{}),
    do: hr(ctx.a, method, path, ["TASK_WORKER"], body, ctx.officer.id)

  defp json(conn), do: Letflow.ModuleConnCase.json(conn)

  defp attrs(ctx, extra \\ %{}) do
    Map.merge(
      %{
        "code" => "000#{System.unique_integer([:positive])}",
        "org_unit_id" => ctx.unit,
        "surname" => "Employeea",
        "name" => "Testov",
        "gender" => "male",
        "status" => "candidate"
      },
      extra
    )
  end

  defp count(t, type),
    do:
      Repo.aggregate(from(l in Latest, where: l.entity_type == ^type), :count,
        prefix: t.schema_name
      )

  test "C-1/C-2: create writes the org employee and the card; read returns both", ctx do
    body =
      attrs(ctx, %{"iin" => "000000000000", "birth_date" => "1990-01-31", "pensioner" => false})

    conn = as_officer(ctx, :post, "/employees", body)
    assert conn.status == 201, conn.resp_body
    card = json(conn)
    assert card["personnel_number"] == body["code"]
    assert card["org_unit_id"] == ctx.unit
    assert card["surname"] == "Employeea"
    assert card["warnings"] == []
    assert count(ctx.a, "hr_employee_card") == 1

    emp =
      Repo.one(from(l in Latest, where: l.entity_type == "org_employee"),
        prefix: ctx.a.schema_name
      )

    assert emp.field_values["full_name"] == "Employeea Testov"
    assert card["org_employee_id"] == emp.record_id

    read = as_officer(ctx, :get, "/employees/#{card["record_id"]}")
    assert read.status == 200
    assert json(read)["iin"] == "000000000000"
    assert json(read)["personnel_number"] == body["code"]
  end

  test "C-3: an org-side refusal writes no card and no employee", ctx do
    assert as_officer(
             ctx,
             :post,
             "/employees",
             attrs(ctx, %{"org_unit_id" => Ecto.UUID.generate()})
           ).status == 404

    assert as_officer(ctx, :post, "/employees", Map.delete(attrs(ctx), "org_unit_id")).status ==
             404

    first = attrs(ctx)
    assert as_officer(ctx, :post, "/employees", first).status == 201
    again = attrs(ctx, %{"code" => first["code"], "surname" => "Other"})
    assert as_officer(ctx, :post, "/employees", again).status in [409, 422]

    assert count(ctx.a, "hr_employee_card") == 1
    assert count(ctx.a, "org_employee") == 1
  end

  test "C-4: field refusals write nothing", ctx do
    long = String.duplicate("x", 1001)

    for extra <- [
          %{"surname" => ""},
          %{"name" => nil},
          %{"gender" => "other"},
          %{"status" => "gone"},
          %{"iin" => "12345678901"},
          %{"iin" => "1234567890123"},
          %{"iin" => "00000000000a"},
          %{"iin" => "000000000000\n"},
          %{"birth_date" => "2999-01-01"},
          %{"birth_date" => "not-a-date"},
          %{"birth_date" => "1990-01-01", "id_doc_issue_date" => "1989-12-31"},
          %{"pensioner" => "yes"},
          %{"residence_address" => long},
          %{"unknown_key" => "x"}
        ] do
      assert as_officer(ctx, :post, "/employees", attrs(ctx, extra)).status == 422, inspect(extra)
    end

    assert count(ctx.a, "hr_employee_card") == 0
    assert count(ctx.a, "org_employee") == 0
  end

  test "C-5: the same full name is a warning, not a refusal", ctx do
    assert json(as_officer(ctx, :post, "/employees", attrs(ctx)))["warnings"] == []
    conn = as_officer(ctx, :post, "/employees", attrs(ctx))
    assert conn.status == 201
    assert json(conn)["warnings"] == ["same_full_name"]
    other = as_officer(ctx, :post, "/employees", attrs(ctx, %{"name" => "Another"}))
    assert json(other)["warnings"] == []
  end

  test "C-6: list filters and pages", ctx do
    codes =
      for n <- 1..3 do
        a = attrs(ctx, %{"surname" => "Sur#{n}", "iin" => String.pad_leading("#{n}", 12, "0")})
        assert as_officer(ctx, :post, "/employees", a).status == 201
        a["code"]
      end

    all = json(as_officer(ctx, :get, "/employees"))
    assert length(all["items"]) == 3
    assert all["next_cursor"] == nil

    page1 = json(as_officer(ctx, :get, "/employees", %{"limit" => "2"}))
    assert length(page1["items"]) == 2

    page2 =
      json(
        as_officer(ctx, :get, "/employees", %{"limit" => "2", "cursor" => page1["next_cursor"]})
      )

    assert length(page2["items"]) == 1
    ids = Enum.map(page1["items"] ++ page2["items"], & &1["record_id"])
    assert length(Enum.uniq(ids)) == 3

    assert [%{"surname" => "Sur2"}] =
             json(as_officer(ctx, :get, "/employees", %{"surname" => "Sur2"}))["items"]

    assert [%{"surname" => "Sur3"}] =
             json(as_officer(ctx, :get, "/employees", %{"iin" => "000000000003"}))["items"]

    assert [%{"surname" => "Sur1"}] =
             json(as_officer(ctx, :get, "/employees", %{"code" => hd(codes)}))["items"]

    assert json(as_officer(ctx, :get, "/employees", %{"code" => "no-such"}))["items"] == []

    for bad <- [%{"limit" => "0"}, %{"limit" => "x"}, %{"cursor" => "nope"}] do
      assert as_officer(ctx, :get, "/employees", bad).status == 422, inspect(bad)
    end
  end

  test "C-6b: the surname prefix filter matches the start of the surname (the picker of the employee, SR-15)",
       ctx do
    for {surname, n} <- [{"Ivanov", 1}, {"Ivanova", 2}, {"Petrov", 3}] do
      a = attrs(ctx, %{"surname" => surname, "iin" => String.pad_leading("#{n}", 12, "0")})
      conn = as_officer(ctx, :post, "/employees", a)
      assert conn.status == 201, conn.resp_body
    end

    surnames = fn params ->
      json(as_officer(ctx, :get, "/employees", params))["items"]
      |> Enum.map(& &1["surname"])
      |> Enum.sort()
    end

    # the start of a surname finds every card that carries it
    assert surnames.(%{"surname_prefix" => "Ivan"}) == ["Ivanov", "Ivanova"]
    # a longer start narrows the list to the cards that carry it
    assert surnames.(%{"surname_prefix" => "Ivanova"}) == ["Ivanova"]
    assert surnames.(%{"surname_prefix" => "Pet"}) == ["Petrov"]
    # a start no card carries finds nothing
    assert surnames.(%{"surname_prefix" => "Smi"}) == []
    # the exact filter of the list page is unchanged: it still matches the whole surname only
    assert surnames.(%{"surname" => "Ivanov"}) == ["Ivanov"]
    assert surnames.(%{"surname" => "Ivan"}) == []
    # a blank prefix is no filter at all
    assert length(json(as_officer(ctx, :get, "/employees", %{"surname_prefix" => ""}))["items"]) ==
             3

    # another tenant never reaches a card of this one through the prefix either (INV-10)
    other = user!(ctx.b.schema_name)
    grant!(ctx.b.schema_name, :TASK_WORKER, ["HrAccess"])

    assert json(
             hr(
               ctx.b,
               :get,
               "/employees",
               ["TASK_WORKER"],
               %{"surname_prefix" => "Ivan"},
               other.id
             )
           )[
             "items"
           ] == []
  end

  test "C-7: no HrAccess is 403; an unknown id is 404", ctx do
    id = json(as_officer(ctx, :post, "/employees", attrs(ctx)))["record_id"]

    for roles <- [[], ["TENANT_ADMIN"], ["TENANT_AUDITOR"]] do
      assert hr(ctx.a, :get, "/employees", roles).status == 403, inspect(roles)
      assert hr(ctx.a, :post, "/employees", roles, attrs(ctx)).status == 403, inspect(roles)
      assert hr(ctx.a, :get, "/employees/#{id}", roles).status == 403, inspect(roles)
    end

    assert count(ctx.a, "hr_employee_card") == 1
    assert as_officer(ctx, :get, "/employees/#{Ecto.UUID.generate()}").status == 404
    assert as_officer(ctx, :get, "/employees/not-a-uuid").status == 404
  end

  test "C-8: another tenant never reads the card (INV-10)", ctx do
    id = json(as_officer(ctx, :post, "/employees", attrs(ctx)))["record_id"]
    other = user!(ctx.b.schema_name)
    grant!(ctx.b.schema_name, :TASK_WORKER, ["HrAccess"])

    assert hr(ctx.b, :get, "/employees/#{id}", ["TASK_WORKER"], %{}, other.id).status == 404
    assert json(hr(ctx.b, :get, "/employees", ["TASK_WORKER"], %{}, other.id))["items"] == []
    # a caller without the granted role holds nothing in tenant B
    assert hr(ctx.b, :get, "/employees", [], %{}, ctx.officer.id).status == 403
    # a tenant_id in the body is never read
    conn =
      hr(
        ctx.b,
        :post,
        "/employees",
        ["TASK_WORKER"],
        Map.put(attrs(ctx), "tenant_id", ctx.a.tenant_id),
        other.id
      )

    assert conn.status in [404, 422]
    assert count(ctx.a, "hr_employee_card") == 1
  end

  test "C-9: the audit line carries field names, never values", ctx do
    body = attrs(ctx, %{"residence_address" => "Invented Street 1"})
    assert as_officer(ctx, :post, "/employees", body).status == 201

    {:ok, %{items: items}} =
      Audit.list_entries(%{
        prefix: ctx.a.schema_name,
        page_size: 100,
        resource_type: "hr_employee_card"
      })

    assert [entry] = items
    assert entry.action == "hr_employee_card.created"
    assert "residence_address" in entry.after_state["fields"]
    refute inspect(entry) =~ "Invented Street"
    refute inspect(entry) =~ "Employeea"
  end

  describe "bank and personal e-mail of the card (T-5357)" do
    @facts %{
      "personal_email" => "person@example.test",
      "bank_name" => "Invented Bank",
      "bank_account" => "KZ000000000000000000",
      "bank_bik" => "INVTKZKA"
    }

    test "written, read, cleared; the audit line carries the names, never the values", ctx do
      body = attrs(ctx, @facts)
      created = as_officer(ctx, :post, "/employees", body)
      assert created.status == 201, created.resp_body
      id = json(created)["record_id"]
      read = json(as_officer(ctx, :get, "/employees/#{id}"))
      for {key, value} <- @facts, do: assert(read[key] == value)

      conn =
        as_officer(ctx, :patch, "/employees/#{id}", %{
          "bank_name" => "Other Bank",
          "personal_email" => ""
        })

      assert conn.status == 200, conn.resp_body
      read = json(as_officer(ctx, :get, "/employees/#{id}"))
      assert read["bank_name"] == "Other Bank"
      assert read["personal_email"] in [nil, ""]

      {:ok, %{items: items}} =
        Audit.list_entries(%{
          prefix: ctx.a.schema_name,
          page_size: 100,
          resource_type: "hr_employee_card"
        })

      text = inspect(items, limit: :infinity, printable_limit: :infinity)
      assert text =~ "bank_account"

      for value <- ["person@example.test", "Invented Bank", "Other Bank", "KZ0000"],
          do: refute(text =~ value)
    end

    test "the bounds count characters, as the web inputs do", ctx do
      name = String.duplicate("б", 200)
      created = as_officer(ctx, :post, "/employees", attrs(ctx, %{"bank_name" => name}))
      assert created.status == 201, created.resp_body
      assert json(created)["record_id"]
    end

    test "a bad e-mail and a text over its bound write nothing", ctx do
      for {key, value} <- [
            {"personal_email", "not-an-address"},
            {"bank_name", String.duplicate("a", 201)},
            {"bank_account", String.duplicate("1", 65)},
            {"bank_name", String.duplicate("б", 201)}
          ] do
        conn = as_officer(ctx, :post, "/employees", attrs(ctx, %{key => value}))
        assert conn.status == 422, "#{key}: #{conn.status} #{conn.resp_body}"
        assert conn.resp_body =~ key
      end

      assert count(ctx.a, "hr_employee_card") == 0
    end

    test "a caller without the card right reads and writes none of them", ctx do
      id = json(as_officer(ctx, :post, "/employees", attrs(ctx, @facts)))["record_id"]

      for roles <- [[], ["TENANT_ADMIN"], ["TENANT_AUDITOR"]] do
        for conn <- [
              hr(ctx.a, :get, "/employees/#{id}", roles),
              hr(ctx.a, :get, "/employees/#{id}/history", roles),
              hr(ctx.a, :patch, "/employees/#{id}", roles, %{"bank_name" => "Changed"})
            ] do
          assert conn.status == 403, inspect(roles)
          refute conn.resp_body =~ "Invented Bank"
        end
      end
    end
  end

  test "C-10: the generic read route hides the card type", ctx do
    assert as_officer(ctx, :post, "/employees", attrs(ctx)).status == 201

    assert {:ok, :denied} =
             Letflow.Entities.TypeAccess.authorized?(
               Ecto.UUID.generate(),
               "hr_employee_card",
               ctx.a.schema_name
             )
  end

  test "U-1: the change is written; the org employee keeps the full name (A-30)", ctx do
    created =
      json(as_officer(ctx, :post, "/employees", attrs(ctx, %{"patronymic" => "Testovich"})))

    id = created["record_id"]

    conn =
      as_officer(ctx, :patch, "/employees/#{id}", %{
        "residence_address" => "Invented Street 2",
        "name" => "Renamed"
      })

    assert conn.status == 200, conn.resp_body
    card = json(conn)
    assert card["residence_address"] == "Invented Street 2"
    assert card["name"] == "Renamed"
    assert card["surname"] == "Employeea"
    assert card["patronymic"] == "Testovich"
    assert card["personnel_number"] == created["personnel_number"]

    read = json(as_officer(ctx, :get, "/employees/#{id}"))
    assert read["residence_address"] == "Invented Street 2"
    assert read["name"] == "Renamed"

    emp =
      Repo.one(from(l in Latest, where: l.entity_type == "org_employee"),
        prefix: ctx.a.schema_name
      )

    assert emp.field_values["full_name"] == "Employeea Renamed Testovich"
  end

  test "U-2: the history shows one row per changed field", ctx do
    created = json(as_officer(ctx, :post, "/employees", attrs(ctx)))
    id = created["record_id"]

    # the create is the baseline of the history, not a row of it
    answer = json(as_officer(ctx, :get, "/employees/#{id}/history"))
    assert answer["items"] == []
    assert answer["truncated"] == false

    conn =
      as_officer(ctx, :patch, "/employees/#{id}", %{
        "residence_address" => "Invented Street 2",
        "status" => "working"
      })

    assert conn.status == 200, conn.resp_body

    items = json(as_officer(ctx, :get, "/employees/#{id}/history"))["items"]
    assert length(items) == 2

    address = Enum.find(items, &(&1["field"] == "residence_address"))
    assert address["old_value"] == nil
    assert address["new_value"] == "Invented Street 2"
    assert address["actor_id"] == ctx.officer.id
    assert address["actor_display_name"] == ctx.officer.display_name
    assert address["changed_at"] =~ ~r/\A\d{4}-\d{2}-\d{2}T/

    status = Enum.find(items, &(&1["field"] == "status"))
    assert status["old_value"] == "candidate"
    assert status["new_value"] == "working"
    assert status["actor_id"] == ctx.officer.id
  end

  test "U-3: the audit line of the change names the fields, never the values", ctx do
    created = json(as_officer(ctx, :post, "/employees", attrs(ctx)))
    id = created["record_id"]

    conn =
      as_officer(ctx, :patch, "/employees/#{id}", %{"residence_address" => "Invented Street 2"})

    assert conn.status == 200, conn.resp_body

    {:ok, %{items: items}} =
      Audit.list_entries(%{
        prefix: ctx.a.schema_name,
        page_size: 100,
        resource_type: "hr_employee_card"
      })

    update = Enum.find(items, &(&1.action == "hr_employee_card.updated"))
    assert update
    assert update.after_state["fields"] == ["residence_address"]
    refute inspect(update) =~ "Invented Street"
    refute inspect(update) =~ "Employeea"
  end

  test "U-4: the refusals write nothing", ctx do
    created = json(as_officer(ctx, :post, "/employees", attrs(ctx)))
    id = created["record_id"]

    # a key that is not a card field
    assert as_officer(ctx, :patch, "/employees/#{id}", %{
             "org_employee_id" => Ecto.UUID.generate()
           }).status ==
             422

    assert as_officer(ctx, :patch, "/employees/#{id}", %{"code" => "000001"}).status == 422

    # a broken value
    assert as_officer(ctx, :patch, "/employees/#{id}", %{"gender" => "other"}).status == 422
    assert as_officer(ctx, :patch, "/employees/#{id}", %{"iin" => "123"}).status == 422
    assert as_officer(ctx, :patch, "/employees/#{id}", %{"surname" => ""}).status == 422

    # a text over 1000 bytes is refused before any per-character work (SF-01)
    assert as_officer(ctx, :patch, "/employees/#{id}", %{
             "residence_address" => String.duplicate("x", 1001)
           }).status ==
             422

    # an IIN over its byte bound is refused before the pattern runs (SF-01)
    assert as_officer(ctx, :patch, "/employees/#{id}", %{"iin" => String.duplicate("1", 5000)}).status ==
             422

    # an unknown id
    assert as_officer(ctx, :patch, "/employees/#{Ecto.UUID.generate()}", %{"name" => "X"}).status ==
             404

    # nothing was written
    card = json(as_officer(ctx, :get, "/employees/#{id}"))
    assert card["gender"] == "male"
    assert card["surname"] == "Employeea"
    assert json(as_officer(ctx, :get, "/employees/#{id}/history"))["items"] == []

    # a dismissed card is read-only (design 4.2)
    assert as_officer(ctx, :patch, "/employees/#{id}", %{"status" => "dismissed"}).status == 200
    assert as_officer(ctx, :patch, "/employees/#{id}", %{"name" => "After"}).status == 422
    assert json(as_officer(ctx, :get, "/employees/#{id}"))["name"] == "Testov"
  end

  test "U-5: no HrAccess is 403; another tenant's card is 404", ctx do
    created = json(as_officer(ctx, :post, "/employees", attrs(ctx)))
    id = created["record_id"]

    for roles <- [[], ["TENANT_ADMIN"], ["TENANT_AUDITOR"]] do
      assert hr(ctx.a, :patch, "/employees/#{id}", roles, %{"name" => "X"}).status == 403
      assert hr(ctx.a, :get, "/employees/#{id}/history", roles).status == 403
    end

    other = user!(ctx.b.schema_name)
    grant!(ctx.b.schema_name, :TASK_WORKER, ["HrAccess"])

    assert hr(ctx.b, :patch, "/employees/#{id}", ["TASK_WORKER"], %{"name" => "X"}, other.id).status ==
             404

    assert hr(ctx.b, :get, "/employees/#{id}/history", ["TASK_WORKER"], %{}, other.id).status ==
             404

    assert json(as_officer(ctx, :get, "/employees/#{id}"))["name"] == "Testov"
  end

  test "U-6: a change with no new value writes nothing", ctx do
    created = json(as_officer(ctx, :post, "/employees", attrs(ctx)))
    id = created["record_id"]

    assert as_officer(ctx, :patch, "/employees/#{id}", %{"name" => "Testov"}).status == 200
    assert json(as_officer(ctx, :get, "/employees/#{id}/history"))["items"] == []

    {:ok, %{items: items}} =
      Audit.list_entries(%{
        prefix: ctx.a.schema_name,
        page_size: 100,
        resource_type: "hr_employee_card"
      })

    refute Enum.any?(items, &(&1.action == "hr_employee_card.updated"))

    assert as_officer(ctx, :get, "/employees/#{Ecto.UUID.generate()}/history").status == 404
  end

  test "U-7: the answer of a change carries the same full name warning; the card is not 'another card'",
       ctx do
    first = json(as_officer(ctx, :post, "/employees", attrs(ctx)))
    second = json(as_officer(ctx, :post, "/employees", attrs(ctx, %{"patronymic" => "Otherov"})))

    # the second card has another patronymic: no warning
    assert second["warnings"] == []

    # the first card takes the patronymic of the second: now another card carries the same
    # three name parts, so the answer of the change warns (A-31) and does not refuse
    conn =
      as_officer(ctx, :patch, "/employees/#{first["record_id"]}", %{"patronymic" => "Otherov"})

    assert conn.status == 200, conn.resp_body
    assert json(conn)["warnings"] == ["same_full_name"]

    # a card whose three name parts no other card carries: the card itself is not "another
    # card", so its own change does not warn
    third = json(as_officer(ctx, :post, "/employees", attrs(ctx, %{"surname" => "Unique"})))
    assert third["warnings"] == []

    conn =
      as_officer(ctx, :patch, "/employees/#{third["record_id"]}", %{"residence_address" => "x"})

    assert conn.status == 200, conn.resp_body
    assert json(conn)["warnings"] == []

    # the other card now warns about the first one
    conn =
      as_officer(ctx, :patch, "/employees/#{second["record_id"]}", %{"residence_address" => "y"})

    assert conn.status == 200, conn.resp_body
    assert json(conn)["warnings"] == ["same_full_name"]
  end

  test "U-8: the change log shows every field of the card, the ticks of the statement too", ctx do
    id = json(as_officer(ctx, :post, "/employees", attrs(ctx)))["record_id"]

    # the statement of the tax deduction (the merged H3 slice writes it onto the same card)
    assert as_officer(ctx, :put, "/employees/#{id}/deductions", %{
             "tax_deduction_3" => true,
             "tax_deduction_7" => true
           }).status == 200

    items = json(as_officer(ctx, :get, "/employees/#{id}/history"))["items"]

    for field <- ["tax_deduction_3", "tax_deduction_7"] do
      row = Enum.find(items, &(&1["field"] == field))
      assert row, "the change log names #{field}"
      assert row["old_value"] == nil
      assert row["new_value"] == true
      assert row["actor_id"] == ctx.officer.id
    end

    # an absent tick that stays unticked is not a change (an absent tick is an unticked one)
    refute Enum.any?(items, &(&1["field"] == "tax_deduction_1"))
  end

  # --- T-4434 (HR slice H3, build task B5): the tax-deduction ticks on the card ---------------

  defp card(ctx), do: json(as_officer(ctx, :post, "/employees", attrs(ctx)))["record_id"]

  defp statement_fields do
    Enum.sort(~w(tax_deduction_1 tax_deduction_2 tax_deduction_3 tax_deduction_4 tax_deduction_5
         tax_deduction_6 tax_deduction_7 tax_deduction_8 tax_deduction_9
         tax_deduction_statement_date))
  end

  defp history(ctx, id) do
    {:ok, rows} =
      Letflow.Entities.RecordHistory.events_page(
        ctx.a.schema_name,
        "hr_employee_card",
        id,
        nil,
        50
      )

    rows
  end

  test "D-1: the ticks and the date of the statement are written on the card", ctx do
    id = card(ctx)

    body = %{
      "tax_deduction_1" => true,
      "tax_deduction_5" => true,
      "tax_deduction_9" => false,
      "tax_deduction_statement_date" => "2026-12-01"
    }

    conn = as_officer(ctx, :put, "/employees/#{id}/deductions", body)
    assert conn.status == 200, conn.resp_body
    card = json(conn)

    assert card["tax_deduction_1"] == true
    assert card["tax_deduction_5"] == true
    assert card["tax_deduction_9"] == false
    assert card["tax_deduction_statement_date"] == "2026-12-01"

    # the rest of the card survives the write
    assert card["surname"] == "Employeea"
    assert is_binary(card["personnel_number"])

    # the read route answers the same
    read = json(as_officer(ctx, :get, "/employees/#{id}"))
    assert read["tax_deduction_1"] == true
    assert read["tax_deduction_statement_date"] == "2026-12-01"

    # the same body writes nothing the second time (no new version of the card)
    versions = length(history(ctx, id))
    assert as_officer(ctx, :put, "/employees/#{id}/deductions", body).status == 200
    assert length(history(ctx, id)) == versions
  end

  test "D-2: a refusal writes nothing", ctx do
    id = card(ctx)

    # a statement is on the card before the refusals, so a half-written refusal would show
    assert as_officer(ctx, :put, "/employees/#{id}/deductions", %{
             "tax_deduction_1" => true,
             "tax_deduction_statement_date" => "2026-12-01"
           }).status == 200

    for body <- [
          %{"tax_deduction_1" => "yes"},
          %{"tax_deduction_1" => nil},
          %{"tax_deduction_1" => 1},
          %{"tax_deduction_statement_date" => "not-a-date"},
          %{"tax_deduction_statement_date" => "2999-01-01"},
          %{"tax_deduction_statement_date" => 20_261_201},
          %{"unknown_key" => true},
          # a body that is not a JSON object arrives as %{"_json" => ...} (Plug.Parsers)
          %{"_json" => [1]}
        ] do
      conn = as_officer(ctx, :put, "/employees/#{id}/deductions", body)
      assert conn.status == 422, inspect(body)
    end

    # the statement is untouched by the refusals
    card = json(as_officer(ctx, :get, "/employees/#{id}"))
    assert card["tax_deduction_1"] == true
    assert card["tax_deduction_statement_date"] == "2026-12-01"
  end

  test "D-3: the body is the statement: a tick it does not carry is unticked", ctx do
    id = card(ctx)

    assert as_officer(ctx, :put, "/employees/#{id}/deductions", %{
             "tax_deduction_2" => true,
             "tax_deduction_statement_date" => "2026-12-01"
           }).status == 200

    card =
      json(as_officer(ctx, :put, "/employees/#{id}/deductions", %{"tax_deduction_2" => false}))

    assert card["tax_deduction_2"] == false
    refute Map.has_key?(card, "tax_deduction_statement_date")
  end

  test "D-4: no HrAccess is 403; an unknown or a foreign id is 404", ctx do
    id = card(ctx)
    body = %{"tax_deduction_1" => true}

    for roles <- [[], ["TENANT_ADMIN"], ["TENANT_AUDITOR"]] do
      assert hr(ctx.a, :put, "/employees/#{id}/deductions", roles, body).status == 403,
             inspect(roles)
    end

    assert as_officer(ctx, :put, "/employees/#{Ecto.UUID.generate()}/deductions", body).status ==
             404

    assert as_officer(ctx, :put, "/employees/not-a-uuid/deductions", body).status == 404

    # another tenant never writes the card (INV-10)
    other = user!(ctx.b.schema_name)
    grant!(ctx.b.schema_name, :TASK_WORKER, ["HrAccess"])

    assert hr(ctx.b, :put, "/employees/#{id}/deductions", ["TASK_WORKER"], body, other.id).status ==
             404

    refute Map.has_key?(json(as_officer(ctx, :get, "/employees/#{id}")), "tax_deduction_1")
  end

  test "D-5: the change log shows the ticks; the audit line carries their names only", ctx do
    id = card(ctx)

    assert as_officer(ctx, :put, "/employees/#{id}/deductions", %{
             "tax_deduction_3" => true,
             "tax_deduction_7" => true
           }).status == 200

    rows = history(ctx, id)

    updated = Enum.find(rows, &(&1.event_type == "ENTITY_RECORD_UPDATED"))
    assert updated.payload["field_values"]["tax_deduction_3"] == true
    assert updated.payload["field_values"]["tax_deduction_7"] == true
    assert updated.actor_id == ctx.officer.id

    {:ok, %{items: items}} =
      Audit.list_entries(%{
        prefix: ctx.a.schema_name,
        page_size: 100,
        resource_type: "hr_employee_card"
      })

    entry = Enum.find(items, &(&1.action == "hr_employee_card.deductions_changed"))

    # the line names the fields and carries no value (the ticks stay out of the audit chain)
    assert entry.after_state == %{"fields" => statement_fields()}
    assert entry.resource_id == id
  end

  test "D-6: a dismissed card is read-only", ctx do
    id =
      json(as_officer(ctx, :post, "/employees", attrs(ctx, %{"status" => "dismissed"})))[
        "record_id"
      ]

    conn = as_officer(ctx, :put, "/employees/#{id}/deductions", %{"tax_deduction_1" => true})
    assert conn.status == 422, conn.resp_body

    refute Map.has_key?(json(as_officer(ctx, :get, "/employees/#{id}")), "tax_deduction_1")
  end

  # T-4742 (SR-15): archive and restore; no delete (owner answer В9, 7 Dec 2026).
  test "A-1: archive needs a reason, hides the card from the list, locks it, logs who/when/why",
       ctx do
    id = card(ctx)
    path = "/employees/#{id}/archive"

    for body <- [%{}, %{"reason" => "   "}, %{"reason" => 5}] do
      conn = as_officer(ctx, :post, path, body)
      assert conn.status == 422, conn.resp_body
      assert conn.resp_body =~ "reason_required"
    end

    long = as_officer(ctx, :post, path, %{"reason" => String.duplicate("x", 1001)})
    assert long.status == 422
    refute json(as_officer(ctx, :get, "/employees/#{id}"))["archived"]

    ok = as_officer(ctx, :post, path, %{"reason" => "made by mistake"})
    assert ok.status == 200, ok.resp_body
    card = json(ok)
    assert card["archived"] == true
    assert card["archive_reason"] == "made by mistake"
    assert card["archived_by"] == ctx.officer.id

    assert as_officer(ctx, :post, path, %{"reason" => "again"}).status == 422

    assert json(as_officer(ctx, :get, "/employees"))["items"] == []
    shown = json(as_officer(ctx, :get, "/employees", %{"archived" => "true"}))["items"]
    assert [%{"record_id" => ^id}] = shown

    # the card is kept and read-only
    assert as_officer(ctx, :get, "/employees/#{id}").status == 200
    assert as_officer(ctx, :patch, "/employees/#{id}", %{"name" => "X"}).status == 422
    assert count(ctx.a, "hr_employee_card") == 1
    assert count(ctx.a, "org_employee") == 1

    rows = json(as_officer(ctx, :get, "/employees/#{id}/history"))["items"]
    reason_row = Enum.find(rows, &(&1["field"] == "archive_reason"))
    assert reason_row["new_value"] == "made by mistake"
    assert reason_row["actor_id"] == ctx.officer.id
    assert is_binary(reason_row["changed_at"])
  end

  test "A-2: restore brings the card back to the default list; a card not archived is refused",
       ctx do
    id = card(ctx)
    assert as_officer(ctx, :post, "/employees/#{id}/restore").status == 422
    assert as_officer(ctx, :post, "/employees/#{id}/archive", %{"reason" => "r"}).status == 200

    back = as_officer(ctx, :post, "/employees/#{id}/restore")
    assert back.status == 200, back.resp_body
    assert json(back)["archived"] == false
    assert [%{"record_id" => ^id}] = json(as_officer(ctx, :get, "/employees"))["items"]
    assert as_officer(ctx, :patch, "/employees/#{id}", %{"name" => "Y"}).status == 200
  end

  test "A-3: there is no delete route: a card with a history is archived, never deleted", ctx do
    id = card(ctx)
    assert as_officer(ctx, :patch, "/employees/#{id}", %{"name" => "Changed"}).status == 200

    # no delete route exists: the card is kept
    assert as_officer(ctx, :delete, "/employees/#{id}").status in [403, 404, 405]
    assert count(ctx.a, "hr_employee_card") == 1

    # the card that carries a history is archived with it, and is still there afterwards
    assert as_officer(ctx, :post, "/employees/#{id}/archive", %{"reason" => "made by mistake"}).status ==
             200

    assert count(ctx.a, "hr_employee_card") == 1

    rows = json(as_officer(ctx, :get, "/employees/#{id}/history"))["items"]
    assert Enum.any?(rows, &(&1["field"] == "archive_reason"))
    assert Enum.any?(rows, &(&1["field"] == "name"))
  end

  test "A-4: no HrAccess is 403; unknown and another tenant's card is 404; audit has no reason",
       ctx do
    id = card(ctx)

    for roles <- [[], ["TENANT_ADMIN"], ["TENANT_AUDITOR"]] do
      assert hr(ctx.a, :post, "/employees/#{id}/archive", roles, %{"reason" => "r"}).status == 403
      assert hr(ctx.a, :post, "/employees/#{id}/restore", roles).status == 403
    end

    other = user!(ctx.b.schema_name)
    grant!(ctx.b.schema_name, :TASK_WORKER, ["HrAccess"])

    for {path, body} <- [{"archive", %{"reason" => "r"}}, {"restore", %{}}] do
      assert hr(ctx.b, :post, "/employees/#{id}/#{path}", ["TASK_WORKER"], body, other.id).status ==
               404

      assert as_officer(ctx, :post, "/employees/#{Ecto.UUID.generate()}/#{path}", body).status ==
               404
    end

    refute json(as_officer(ctx, :get, "/employees/#{id}"))["archived"]

    assert as_officer(ctx, :post, "/employees/#{id}/archive", %{"reason" => "secret-reason"}).status ==
             200

    entries =
      Repo.all(from(e in Audit.Entry, where: e.resource_id == ^id), prefix: ctx.a.schema_name)

    assert Enum.any?(entries, &(&1.action == "hr_employee_card.updated"))
    refute inspect(entries) =~ "secret-reason"
  end

  test "A-5: the limit of the reason is a CHARACTER count, so a Russian reason of 1000 characters is kept",
       ctx do
    id = card(ctx)

    # 1000 characters of Cyrillic are 2000 bytes. The screen states 1000 characters (the textarea of the
    # archive dialog), so the server counts characters: a byte count refused a reason the user could not
    # shorten any further (the gui_review finding of 18 Dec 2026).
    reason = String.duplicate("Ошибка", 200) |> String.slice(0, 1000)
    assert String.length(reason) == 1000
    assert byte_size(reason) == 2000

    ok = as_officer(ctx, :post, "/employees/#{id}/archive", %{"reason" => reason})
    assert ok.status == 200, ok.resp_body
    assert json(ok)["archive_reason"] == reason

    # one character more is refused, and the refusal names the length
    other = card(ctx)
    too_long = as_officer(ctx, :post, "/employees/#{other}/archive", %{"reason" => reason <> "!"})
    assert too_long.status == 422
    assert too_long.resp_body =~ "reason_too_long"
    refute json(as_officer(ctx, :get, "/employees/#{other}"))["archived"]
  end

  test "A-6: a dismissed card is read-only: the archive is refused", ctx do
    id =
      json(as_officer(ctx, :post, "/employees", attrs(ctx, %{"status" => "dismissed"})))[
        "record_id"
      ]

    conn = as_officer(ctx, :post, "/employees/#{id}/archive", %{"reason" => "made by mistake"})
    assert conn.status == 422, conn.resp_body
    assert conn.resp_body =~ "card_read_only"

    # the card is unchanged: not archived, still dismissed
    card = json(as_officer(ctx, :get, "/employees/#{id}"))
    refute card["archived"]
    assert card["status"] == "dismissed"

    # the card keeps its place in the list of the company (it is not archived out of it)
    ids = json(as_officer(ctx, :get, "/employees"))["items"] |> Enum.map(& &1["record_id"])
    assert id in ids
  end

  # --- T-5634: the dates are judged on the day of the tenant, not on the UTC day ------------------

  # `OtherDayZone` gives the tenant a day that differs from the UTC day at every hour: ahead of it,
  # the tenant's today is refused by a UTC comparison; behind it, the tenant's tomorrow is taken.
  test "T-5634: a birth date is judged on the day of the tenant", ctx do
    day = Letflow.OtherDayZone.set!(ctx.a.tenant_id)
    create = &as_officer(ctx, :post, "/employees", attrs(ctx, %{"birth_date" => &1}))

    assert create.(Date.to_iso8601(Date.add(day, 1))).status == 422
    assert create.(Date.to_iso8601(day)).status == 201
  end

  test "T-5634: a deduction statement date is judged on the day of the tenant", ctx do
    id = card(ctx)
    day = Letflow.OtherDayZone.set!(ctx.a.tenant_id)

    put = fn date ->
      as_officer(ctx, :put, "/employees/#{id}/deductions", %{
        "tax_deduction_1" => true,
        "tax_deduction_statement_date" => Date.to_iso8601(date)
      })
    end

    assert put.(Date.add(day, 1)).status == 422
    assert put.(day).status == 200
  end

  test "T-5634: archived_at is the day of the tenant", ctx do
    id = card(ctx)
    day = Letflow.OtherDayZone.set!(ctx.a.tenant_id)

    conn =
      as_officer(ctx, :post, "/employees/#{id}/archive", %{"reason" => "Invented reason"})

    assert conn.status == 200, conn.resp_body
    assert json(conn)["archived_at"] == Date.to_iso8601(day)
  end
end

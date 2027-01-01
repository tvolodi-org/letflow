defmodule Letflow.Modules.Hr.OrderPrintTest do
  @moduledoc """
  T-4592: the printed register of the HR order series -- the filtered list of the orders of one
  series, one line per order (the number, the date, the kind and the employees).

  Tests: P-1 the register of the series prints the approved orders with their number, the date,
  the kind, the short names of the employees and their state; P-2 the register holds no IIN and no
  document number; P-3 a draft has no number, so its line carries none; P-4 the filters of the
  screen (the series, the state, the year) decide the rows; P-5 the refusals (a bad series, a bad
  state, a bad year, a bad format, a bad language) write nothing; P-6 a caller without
  `:HrAccess` is refused (403) and another tenant never sees the orders of this tenant (INV-1,
  INV-10); P-7 the kind column of every row carries the wording of the print catalog, never the
  key of the kind (the `leave` kind, the review finding of 15 Dec 2026); P-8 the register carries
  a note that says whether it holds every order the filter selected or only the first ones (the
  cap of the list of the server).

  `async: false`: tenant provisioning switches the sandbox to `:auto`. Invented people only
  (D-261).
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
  alias Letflow.Modules.Hr.OrderPrint
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Org
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4592-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4592-b")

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

    # T-4592 (the trunk of 16 Dec 2026, T-4555): the HR access is a ROLE permission now, not a
    # list of people. The grant goes to the role the calls of this file carry (TENANT_ADMIN), so
    # every user who holds that role gets the register; a caller of another role does not.
    officer = user!(a.schema_name)

    {:ok, _} =
      TenantGrants.put_role(a.schema_name, :TENANT_ADMIN, ["HrAccess"], %{user_id: officer.id})

    officer_b = user!(b.schema_name)

    {:ok, _} =
      TenantGrants.put_role(b.schema_name, :TENANT_ADMIN, ["HrAccess"], %{user_id: officer_b.id})

    {:ok,
     a: a,
     b: b,
     o: officer.id,
     ob: officer_b.id,
     c1: card!(a.schema_name, "working"),
     c2: card!(a.schema_name, "working"),
     other: user!(a.schema_name).id}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4592 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4592-install-trace")
    |> Letflow.Routers.TenantModules.call(@install_opts)
  end

  defp user!(schema) do
    n = System.unique_integer([:positive])

    %User{}
    |> User.create_changeset(%{
      "username" => "hrofficer#{n}",
      "email" => "hrofficer#{n}@example.test",
      "display_name" => "Invented Person #{n}"
    })
    |> Repo.insert!(prefix: schema)
  end

  # An invented card written under the hr Owner (the generic routes refuse the managed type).
  defp card!(schema, status, extra \\ %{}) do
    n = System.unique_integer([:positive])

    fv =
      Map.merge(
        %{
          "org_employee_id" => org_employee!(schema),
          "surname" => "Testov#{n}",
          "name" => "Aman",
          "gender" => "male",
          "status" => status
        },
        extra
      )

    owner = ManagedTypes.owner_for!(Hr)

    attrs = %{
      entity_type: "hr_employee_card",
      field_values: fv,
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: invented card)
    {:ok, %{record: r}} = Records.create_record(attrs, schema, owner)
    r.record_id
  end

  # An invented org employee (the card's real foreign key points at it), made through the org API.
  defp org_employee!(schema) do
    n = System.unique_integer([:positive])
    o = fn -> %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()} end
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

    emp["record_id"]
  end

  defp hr_call(t, method, path, user_id, body \\ %{}, query \\ %{}, roles \\ ["TENANT_ADMIN"]) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> Map.put(:query_params, query)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4592-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  defp bonus(ids, extra) do
    lines = Enum.map(ids, &%{"employee_id" => &1, "amount" => "150000.50"})

    Map.merge(
      %{
        "kind" => "bonus",
        "order_date" => "2026-03-10",
        "basis" => "Quarter results",
        "employees" => ids,
        "body" => %{"reason" => "Quarter results", "lines" => lines}
      },
      extra
    )
  end

  defp create!(t, o, ids, extra \\ %{}) do
    conn = hr_call(t, :post, "/orders", o, bonus(ids, extra))
    assert conn.status == 201
    body_of(conn)
  end

  defp approved!(t, o, ids) do
    id = create!(t, o, ids)["record_id"]
    assert hr_call(t, :post, "/orders/#{id}/approve", o).status == 200
    id
  end

  # The printed register of a series, as a `.docx` (the text of `word/document.xml`).
  defp register(t, user, query, roles \\ ["TENANT_ADMIN"]) do
    hr_call(t, :get, "/orders/print-register", user, %{}, query, roles)
  end

  # The line of one order of the register, as the mapper of the print builds it.
  defp register_line(ctx, kind, lang \\ "ru") do
    %{a: a, c1: c1} = ctx

    order = %{
      "kind" => kind,
      "state" => "draft",
      "order_date" => "2026-03-10",
      "employees" => [c1]
    }

    {:ok, _form, data} =
      OrderPrint.register_data(a.schema_name, [order], %{"series" => "k"}, lang)

    data
  end

  defp docx_text(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {name, _} -> name == ~c"word/document.xml" end)
    String.replace(xml, ~r/<[^>]*>/, " ")
  end

  defp conn_text(conn) do
    assert conn.status == 200, conn.resp_body
    docx_text(conn.resp_body)
  end

  defp content_type(conn),
    do: conn |> Plug.Conn.get_resp_header("content-type") |> List.first()

  test "P-1: the register of the series prints the orders with the number, the date, the kind and the employees",
       ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = approved!(a, o, [c1])
    order = body_of(hr_call(a, :get, "/orders/#{id}", o))
    assert order["state"] == "approved"

    conn = register(a, o, %{"series" => "k", "format" => "docx"})
    assert conn.status == 200

    assert content_type(conn) ==
             "application/vnd.openxmlformats-officedocument.wordprocessingml.document"

    text = docx_text(conn.resp_body)
    # the printed number of the order: the plain number of the register row and the letters of the
    # series (not the system label "HR-2026-01-К")
    assert text =~ "01-К"
    refute text =~ "HR-2026"
    # the date of the order, the kind, the short name of the employee and the state
    assert text =~ "10.03.2026"
    assert text =~ "Премирование"
    assert text =~ "Testov"
    assert text =~ "Утверждён"
  end

  test "P-2: the register holds no IIN and no document number", ctx do
    %{a: a, o: o} = ctx
    # invented values, stored on the card: a register that printed either field would show them
    stored = %{"iin" => "987650432109", "id_doc_number" => "DOC77400123"}
    approved!(a, o, [card!(a.schema_name, "working", stored)])

    text = conn_text(register(a, o, %{"series" => "k", "format" => "docx"}))
    assert text =~ "Testov"

    for value <- Map.values(stored) do
      refute text =~ value
    end
  end

  test "P-9: every employee of an order is printed, over continuation rows", ctx do
    %{a: a, o: o} = ctx
    ids = for _ <- 1..60, do: card!(a.schema_name, "working")
    id = approved!(a, o, ids)
    order = body_of(hr_call(a, :get, "/orders/#{id}", o))

    text = conn_text(register(a, o, %{"series" => "k", "format" => "docx"}))

    names = for card <- ids, do: Letflow.Modules.Hr.Orders.short_name(a.schema_name, card)
    assert length(Enum.uniq(names)) == 60
    assert Enum.reject(names, &String.contains?(text, &1)) == []

    {:ok, _form, data} =
      OrderPrint.register_data(a.schema_name, [order], %{"series" => "k"}, "ru")

    [first | rest] = data["lines"]
    assert first["no"] == "1"
    assert rest != []
    assert Enum.all?(data["lines"], &(String.length(&1["employees"]) <= 500))

    for line <- rest do
      assert Map.take(line, ~w(no number date kind state)) ==
               Map.new(~w(no number date kind state), &{&1, ""})
    end
  end

  test "P-3: a draft has no number, so its line carries none", ctx do
    %{a: a, o: o, c1: c1} = ctx
    _draft = create!(a, o, [c1])["record_id"]

    text = conn_text(register(a, o, %{"series" => "k", "format" => "docx"}))
    # the line of the draft is in the register: the date, the kind, the employee and the state
    assert text =~ "10.03.2026"
    assert text =~ "Премирование"
    assert text =~ "Testov"
    assert text =~ "Черновик"
    # and it carries no number
    refute text =~ "01-К"
  end

  test "P-4: the filters of the screen decide the rows of the register", ctx do
    %{a: a, o: o, c1: c1} = ctx
    approved!(a, o, [c1])
    _draft = create!(a, o, [c1])
    _older = create!(a, o, [c1], %{"order_date" => "2025-01-05"})["record_id"]

    # only the approved order of the year
    text =
      conn_text(
        register(a, o, %{
          "series" => "k",
          "year" => "2026",
          "state" => "approved",
          "format" => "docx"
        })
      )

    assert text =~ "01-К"

    # the year alone decides: no state filter, the draft of 2025 is out and the one of 2026 is in
    text = conn_text(register(a, o, %{"series" => "k", "year" => "2026", "format" => "docx"}))
    assert text =~ "10.03.2026"
    assert text =~ "Черновик"
    refute text =~ "05.01.2025"

    text = conn_text(register(a, o, %{"series" => "k", "year" => "2025", "format" => "docx"}))
    assert text =~ "05.01.2025"
    refute text =~ "10.03.2026"

    # the state filter of the drafts: no number in the register
    text = conn_text(register(a, o, %{"series" => "k", "state" => "draft", "format" => "docx"}))
    refute text =~ "01-К"

    # another series holds nothing of this one
    text = conn_text(register(a, o, %{"series" => "p", "format" => "docx"}))
    refute text =~ "01-К"
  end

  test "P-5: the refusals write nothing", ctx do
    %{a: a, o: o, c1: c1} = ctx
    id = approved!(a, o, [c1])

    for query <- [
          # no series
          %{},
          # an unknown series
          %{"series" => "zz"},
          # an unknown state
          %{"series" => "k", "state" => "zz"},
          # an unknown year
          %{"series" => "k", "year" => "20x6"},
          %{"series" => "k", "format" => "xls"},
          %{"series" => "k", "lang" => "en"}
        ] do
      conn = register(a, o, query)
      assert conn.status == 422, inspect(query)
      assert conn.resp_body =~ "field_invalid" or conn.resp_body =~ "invalid_"
    end

    # the order is untouched by a refused print
    assert body_of(hr_call(a, :get, "/orders/#{id}", o))["state"] == "approved"
  end

  test "P-6: a caller without HrAccess is refused, another tenant sees nothing", ctx do
    %{a: a, b: b, o: o, ob: ob, c1: c1, other: other} = ctx
    approved!(a, o, [c1])

    # the caller of a role that carries no grant is refused (the grant is per role, T-4555)
    assert register(a, other, %{"series" => "k"}, ["TASK_WORKER"]).status == 403
    # the register of another tenant holds nothing of this tenant (INV-1)
    text = conn_text(register(b, ob, %{"series" => "k", "format" => "docx"}))
    refute text =~ "01-К"
  end

  test "P-7: the kind column carries the wording of the catalog, never the key of the kind",
       ctx do
    # every kind of the module has a wording in the print catalog (the `leave` kind had none:
    # its line printed the raw key)
    for kind <- Letflow.Modules.Hr.OrderKinds.kinds() do
      line = register_line(ctx, kind)["lines"] |> List.first()
      refute line["kind"] == kind, "the kind #{kind} prints its own key"
      assert line["kind"] != ""
    end

    # the wording of the `leave` kind, in the two languages of the print
    assert register_line(ctx, "leave")["lines"] |> List.first() |> Map.get("kind") == "Отпуск"

    assert register_line(ctx, "leave", "kk")["lines"] |> List.first() |> Map.get("kind") ==
             "Демалыс"
  end

  test "P-8: the register says whether it holds every order of the filter or only the first ones",
       ctx do
    # a register the server cut at its cap says how many of the orders it shows
    %{a: a, c1: c1} = ctx

    order = %{
      "kind" => "leave",
      "state" => "draft",
      "order_date" => "2026-03-10",
      "employees" => [c1]
    }

    {:ok, _form, data} =
      OrderPrint.register_data(a.schema_name, [order], %{"series" => "k"}, "ru", true)

    assert data["note"] =~ "500"
    refute data["note"] =~ "{n}"

    # a register that holds every order the filter selected says so
    {:ok, _form, data} =
      OrderPrint.register_data(a.schema_name, [order], %{"series" => "k"}, "ru", false)

    assert data["note"] =~ "все приказы"
    refute data["note"] =~ "500"
  end

  test "P-8b: the printed register carries the note under its rows", ctx do
    %{a: a, o: o, c1: c1} = ctx
    approved!(a, o, [c1])

    text = conn_text(register(a, o, %{"series" => "k", "format" => "docx"}))
    # the label of the note and its wording: the register of one order holds every order the
    # filter selected, so it says so
    assert text =~ "Примечание"
    assert text =~ "все приказы"
  end
end

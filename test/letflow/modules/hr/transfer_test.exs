defmodule Letflow.Modules.Hr.TransferTest do
  @moduledoc """
  T-4775 (HR slice H8, build task H8-1; design `docs/bp/hr/h8-order-transfer.md` 3.1, 3.3, 3.5
  and 3.6): the transfer order as a kind of the order registry.

  The kind `transfer` (the К series, one working card), the fields of its body (the new unit, the
  new position, the date the move begins), the data checks C1 to C5 of the design, the re-check
  of the placement at the approval (D8), the print of the kind and the cancellation by a
  cancelling order.

  Invented people only (D-261). `async: false` (tenant provisioning).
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
  alias Letflow.NumberSequences
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4775-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4775-b")

    on_exit(fn ->
      for t <- [a, b] do
        Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(x in SolutionPackArtefactBase, where: x.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^t.tenant_id))
      end
    end)

    [o, ob] =
      for t <- [a, b] do
        {:ok, _} = EventTypes.seed!(t.schema_name)
        assert install(t.tenant_id, "org").status == 201
        assert install(t.tenant_id, "hr").status == 201
        officer = user!(t.schema_name)

        {:ok, _} =
          TenantGrants.put_role(t.schema_name, :TENANT_ADMIN, ["HrAccess"], %{
            user_id: officer.id,
            credential: "test",
            trace_id: "t4775-grant-trace"
          })

        officer.id
      end

    # The employee works in the unit `home`; the transfer moves them to the unit `other`.
    home = unit!(a.schema_name, "Home unit")
    other = unit!(a.schema_name, "Other unit")
    pos_other = position!(a.schema_name, "Engineer", other)
    pos_home = position!(a.schema_name, "Clerk", home)
    emp = card!(a.schema_name, "working", home)
    cand = card!(a.schema_name, "candidate", home)
    foreign_unit = unit!(b.schema_name, "Foreign unit")

    {:ok,
     a: a,
     b: b,
     o: o,
     ob: ob,
     emp: emp,
     cand: cand,
     home: home,
     other: other,
     pos_home: pos_home,
     pos_other: pos_other,
     foreign_unit: foreign_unit}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4775 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4775-install-trace")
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

  # A fresh idempotency key per write: the org module refuses a reused one.
  defp opts do
    %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}
  end

  # An invented unit of the tenant, with its own company and site.
  defp unit!(schema, name) do
    n = System.unique_integer([:positive])
    bin = String.pad_leading("#{n}", 12, "1")

    {:ok, le} =
      Org.create_legal_entity(
        schema,
        %{"code" => "LE#{n}", "name" => "Co #{n}", "bin" => bin},
        opts()
      )

    {:ok, site} =
      Org.create_site(
        schema,
        %{"code" => "S#{n}", "name" => "Site", "legal_entity_id" => le["record_id"]},
        opts()
      )

    {:ok, unit} =
      Org.create_unit(
        schema,
        %{
          "code" => "U#{n}",
          "name" => name,
          "legal_entity_id" => le["record_id"],
          "site_id" => site["record_id"]
        },
        opts()
      )

    unit["record_id"]
  end

  defp position!(schema, name, unit_id) do
    n = System.unique_integer([:positive])

    {:ok, position} =
      Org.create_position(
        schema,
        %{"code" => "P#{n}", "name" => name, "org_unit_id" => unit_id},
        opts()
      )

    position["record_id"]
  end

  # An invented card written under the hr Owner (the generic routes refuse the managed type).
  defp card!(schema, status, unit_id) do
    n = System.unique_integer([:positive])
    o = opts()

    {:ok, emp} =
      Org.create_employee(
        schema,
        %{
          "code" => "E#{n}",
          "full_name" => "Invented Person #{n}",
          "org_unit_id" => unit_id
        },
        o
      )

    fv = %{
      "org_employee_id" => emp["record_id"],
      "surname" => "Testov#{n}",
      "name" => "Aman",
      "gender" => "male",
      "status" => status
    }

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

  defp hr_call(t, method, path, user_id, body \\ %{}, query \\ %{}) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> Map.put(:query_params, query)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: ["TENANT_ADMIN"]})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4775-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)

  defp today, do: Letflow.HrYearClock.today() |> Date.to_iso8601()

  # The order of a transfer: the employee, the new unit, the new position and the date of the move.
  # `body` adds to (or replaces a key of) the body of the kind.
  defp transfer(card, unit_id, position_id, body) do
    %{
      "kind" => "transfer",
      "order_date" => today(),
      "basis" => "Staffing plan of the unit",
      "employees" => [card],
      "body" =>
        %{"new_unit_id" => unit_id, "new_position_id" => position_id, "from_date" => today()}
        |> Map.merge(body)
    }
  end

  defp create(t, o, card, unit_id, position_id, body \\ %{}) do
    hr_call(t, :post, "/orders", o, transfer(card, unit_id, position_id, body))
  end

  test "T-1: a transfer draft is created (the К series, one card, no number yet)", %{
    a: a,
    o: o,
    emp: emp,
    other: other,
    pos_other: pos_other
  } do
    conn = create(a, o, emp, other, pos_other)
    assert conn.status == 201
    order = body_of(conn)
    assert order["kind"] == "transfer"
    assert order["series"] == "k"
    assert order["state"] == "draft"
    assert order["employees"] == [emp]
    assert order["body"]["new_unit_id"] == other
    assert order["body"]["from_date"] == today()
    refute Map.has_key?(order, "number")
  end

  test "T-2: the data checks of the kind refuse and write nothing", %{
    a: a,
    o: o,
    emp: emp,
    cand: cand,
    home: home,
    other: other,
    pos_home: pos_home,
    pos_other: pos_other,
    foreign_unit: foreign_unit
  } do
    # C2: a unit that is not there, and a unit of another tenant, are the same 404 (INV-5).
    unknown = create(a, o, emp, Ecto.UUID.generate(), "")
    foreign = create(a, o, emp, foreign_unit, "")
    assert unknown.status == 404
    assert foreign.status == 404
    assert unknown.resp_body == foreign.resp_body

    # C2: a unit that is there but is retired (the unit of the transfer is not live).
    gone = unit!(a.schema_name, "Retired unit")
    {:ok, _} = Org.retire_unit(a.schema_name, gone, opts())
    conn = create(a, o, emp, gone, "")
    assert conn.status == 422
    assert conn.resp_body =~ "unit_inactive"

    # C3: a position that is not there is the same 404.
    conn = create(a, o, emp, other, Ecto.UUID.generate())
    assert conn.status == 404

    # C3: a position of another unit.
    conn = create(a, o, emp, other, pos_home)
    assert conn.status == 422
    assert conn.resp_body =~ "position_not_in_unit"

    # C1: the card does not work.
    conn = create(a, o, cand, other, pos_other)
    assert conn.status == 422
    assert conn.resp_body =~ "employees_invalid"

    # C1: a dismissed card does not work either (the clause refuses both).
    dismissed = card!(a.schema_name, "dismissed", home)
    conn = create(a, o, dismissed, other, pos_other)
    assert conn.status == 422
    assert conn.resp_body =~ "employees_invalid"

    # C5: the transfer changes nothing (the same unit, the same empty position).
    conn = create(a, o, emp, home, "")
    assert conn.status == 422
    assert conn.resp_body =~ "transfer_no_change"

    # C4: the date of the move is not a date.
    conn = create(a, o, emp, other, pos_other, %{"from_date" => "not-a-date"})
    assert conn.status == 422
    assert conn.resp_body =~ "field_invalid"

    # A body with a key the kind does not name is refused.
    conn = create(a, o, emp, other, pos_other, %{"salary" => "100"})
    assert conn.status == 422
    assert conn.resp_body =~ "field_invalid"

    # Nothing was written: the list of the orders is empty.
    listed = body_of(hr_call(a, :get, "/orders", o))
    assert listed["items"] == []
  end

  test "T-3: the checks run again at the approval (D8): a retired position refuses it and no number is used",
       %{a: a, o: o, emp: emp, other: other, pos_other: pos_other} do
    conn = create(a, o, emp, other, pos_other)
    assert conn.status == 201
    id = body_of(conn)["record_id"]

    # The position of the draft is retired after the draft was written.
    {:ok, _} = Org.retire_position(a.schema_name, pos_other, opts())

    conn = hr_call(a, :post, "/orders/#{id}/approve", o)
    assert conn.status == 422
    assert conn.resp_body =~ "position_inactive"

    # The order is still a draft and has no number: the approval rolled back.
    order = body_of(hr_call(a, :get, "/orders/#{id}", o))
    assert order["state"] == "draft"
    refute Map.has_key?(order, "number")
  end

  test "T-4: the approval numbers the order in the К series and writes the register row", %{
    a: a,
    o: o,
    emp: emp,
    other: other,
    pos_other: pos_other
  } do
    id = body_of(create(a, o, emp, other, pos_other))["record_id"]

    conn = hr_call(a, :post, "/orders/#{id}/approve", o)
    assert conn.status == 200
    order = body_of(conn)
    assert order["state"] == "approved"
    assert order["number"] =~ "К"

    # The order of the К register carries the line of the order.
    listed = body_of(hr_call(a, :get, "/orders?series=k", o))
    assert Enum.map(listed["items"], & &1["record_id"]) == [id]
  end

  test "T-5: the print of the kind carries the names of the new unit and position and the date",
       %{a: a, o: o, emp: emp, other: other, pos_other: pos_other} do
    id = body_of(create(a, o, emp, other, pos_other))["record_id"]
    assert hr_call(a, :post, "/orders/#{id}/approve", o).status == 200

    {:ok, order} = Letflow.Modules.Hr.Orders.get(a.schema_name, id)
    {:ok, form, data} = OrderPrint.data(a.schema_name, order, "ru")

    assert form == "hr_order_transfer"
    assert data["new_unit"] == "Other unit"
    assert data["new_position"] == "Engineer"
    assert data["from_date"] == printed_date(today())
    # The employee is the order's own employees (the short names), never an id.
    assert data["employees"] =~ "Testov"
    refute data["employees"] =~ emp
  end

  test "T-6: the empty form of the kind carries no value", %{a: a, o: o} do
    assert OrderPrint.empty_data("transfer") == {:ok, "hr_order_transfer", %{}}

    conn = hr_call(a, :get, "/orders/print-empty", o, %{}, %{"kind" => "transfer"})
    assert conn.status == 200
    assert byte_size(conn.resp_body) > 0
  end

  test "T-7: a transfer order is cancelled by a cancelling order (the reversal of the kind)",
       %{a: a, o: o, emp: emp, other: other, pos_other: pos_other} do
    id = body_of(create(a, o, emp, other, pos_other))["record_id"]
    approved = body_of(hr_call(a, :post, "/orders/#{id}/approve", o))
    assert approved["state"] == "approved"

    conn =
      hr_call(a, :post, "/orders/#{id}/cancel", o, %{
        "order_date" => "2026-06-15",
        "reason" => "Entered in error",
        "basis" => "Memo 5"
      })

    assert conn.status == 201
    cancelling = body_of(conn)["record_id"]

    conn = hr_call(a, :post, "/orders/#{cancelling}/approve", o)
    assert conn.status == 200

    order = body_of(hr_call(a, :get, "/orders/#{id}", o))
    assert order["state"] == "cancelled"

    # The number of the cancelled order stays used: the gap log of the К register carries it
    # (the row of the register of the order, not the order itself).
    reg = order["register_row_id"]

    assert [%{outcome: "gap"} = gap] =
             NumberSequences.list_gap_log(a.schema_name, record_ids: [reg])

    assert gap.number == series_number(approved["number"])
  end

  test "T-8: the filled print of an approved transfer order carries the new unit and position, and the order becomes printed",
       %{a: a, o: o, emp: emp, other: other, pos_other: pos_other} do
    id = body_of(create(a, o, emp, other, pos_other))["record_id"]
    approved = body_of(hr_call(a, :post, "/orders/#{id}/approve", o))
    number = approved["number"]
    assert number =~ "К"

    conn = hr_call(a, :post, "/orders/#{id}/print", o, %{}, %{"format" => "docx"})
    assert conn.status == 200, conn.resp_body

    text = docx_text(conn.resp_body)
    assert text =~ "ПРИКАЗ о переводе работника"
    assert text =~ "Other unit"
    assert text =~ "Engineer"
    assert text =~ printed_date(today())
    # The number of the series is fixed at the approval and printed on the form (without the
    # system label of the counter).
    assert text =~ String.replace(number, ~r/^HR-\d{4}-/, "")

    # The print makes the order `printed`.
    order = body_of(hr_call(a, :get, "/orders/#{id}", o))
    assert order["state"] == "printed"
  end

  defp docx_text(bin) do
    {:ok, files} = :zip.unzip(bin, [:memory])
    {_, xml} = Enum.find(files, fn {name, _} -> name == ~c"word/document.xml" end)
    String.replace(xml, ~r/<[^>]*>/, " ")
  end

  defp printed_date(iso) do
    [y, m, d] = String.split(iso, "-")
    "#{d}.#{m}.#{y}"
  end

  # The numeric part of a number of the К series ("HR-2026-01-К" -> 1).
  defp series_number(number) do
    [_prefix, _year, digits | _rest] = String.split(number, "-")
    String.to_integer(digits)
  end
end

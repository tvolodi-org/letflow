Code.require_file("documents_fixture.exs", __DIR__)

defmodule Letflow.Modules.Assets.KindsTest do
  @moduledoc """
  GH #3889 / REQ-753 (assets C11): save, replace, list and the issue checks of the change, hand over
  and write off documents through the full `Letflow.Router` with real OIDC bearer tokens. Tests: K1
  save and list, K2 replace, K3 every issue refusal (nothing issued, no number), N1 the INV-10
  cross-tenant negatives, S1 the scoped caller and an API token. Committed tenants, Sandbox `:auto`,
  `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.AssetsDocsFixture, as: D
  alias Letflow.AssetsRegisterFixture, as: S
  alias Letflow.Identity.User
  alias Letflow.ModuleConnCase, as: M
  alias Letflow.Modules.Installs
  alias Letflow.Repo
  alias Letflow.Support.RoleScopeGrantsFixture, as: RSG

  @moduletag timeout: 240_000

  setup do
    ctx = D.setup!([:a, :b, :s])
    {:ok, Map.merge(ctx, D.tenant_b!(ctx))}
  end

  defp reason(conn, status), do: conn |> D.status!(status) |> Map.fetch!("reason")
  defp strip(body), do: M.strip(body)

  defp bodies(ctx) do
    to = D.place!(ctx.schema)
    [D.change_body(ctx.ma), D.handover_body(ctx.ma, to), D.writeoff_body(ctx.ma)]
  end

  # issue answers 422 with `want` and `extras`; nothing is issued, no number is taken
  defp refused!(ctx, body, want, extras \\ %{}) do
    doc = D.save!(ctx, body)
    before = D.written(ctx.schema)
    conn = D.request(:post, "/documents/#{doc["id"]}/issue", ctx.tok_a)
    json = D.status!(conn, 422)
    assert json["reason"] == want, inspect({want, json})
    for {k, v} <- extras, do: assert(json[k] == v, inspect({k, json}))
    assert D.get!(ctx, doc["id"])["state"] == "draft"
    assert D.get!(ctx, doc["id"])["number"] == nil
    assert D.written(ctx.schema) == before
  end

  # The rows of the child type `assets_writeoff_commission_member` of the tenant (REQ-777).
  defp member_rows(schema) do
    Repo.aggregate(
      from(r in Letflow.Entities.Record.Latest,
        where: r.entity_type == "assets_writeoff_commission_member" and not r.deleted
      ),
      :count,
      prefix: schema
    )
  end

  # A body refused at save (REQ-777): 422 with the reason and the field, and nothing written.
  defp refused_at_save!(ctx, body, want, extras) do
    before = D.written(ctx.schema)

    json = D.request(:post, "/documents", ctx.tok_a, body) |> D.status!(422)

    assert json["reason"] == want, inspect({want, json})
    for {k, v} <- extras, do: assert(json[k] == v, inspect({k, json}))
    assert D.written(ctx.schema) == before
  end

  # The four commission keys of a write off (REQ-777).
  defp commission_body(m, extra \\ %{}) do
    Map.merge(
      %{
        "commission_order_number" => "12/2026",
        "commission_order_date" => "2026-11-07",
        "commission_chair_id" => m.employee,
        "commission_member_ids" => [m.employee2]
      },
      extra
    )
  end

  describe "K1 save, K2 replace" do
    test "each kind is saved as a draft, listed by kind, and replaced as a whole", ctx do
      for body <- bodies(ctx) do
        kind = body["kind"]
        doc = D.save!(ctx, body)
        assert doc["kind"] == kind and doc["state"] == "draft" and doc["number"] == nil

        for {key, value} <- Map.drop(body, ["kind", "lines", "event_time"]) do
          assert doc[key] == value, "#{kind} #{key}"
        end

        list = D.request(:get, "/documents?kind=#{kind}", ctx.tok_a) |> D.status!(200)
        assert Enum.map(list["rows"], & &1["id"]) == [doc["id"]]

        # replace: the whole body, so an omitted optional key is gone
        replaced = Map.delete(body, "note")

        again =
          D.request(:put, "/documents/#{doc["id"]}", ctx.tok_a, replaced) |> D.status!(200)

        assert again["id"] == doc["id"] and length(again["lines"]) == 1

        other = Map.put(body, "org_unit_id", D.unit!(ctx.schema))

        assert reason(D.request(:put, "/documents/#{doc["id"]}", ctx.tok_a, other), 422) ==
                 "field_invalid"
      end
    end

    test "a write off keeps its reason; a reason is refused at save", ctx do
      body = D.writeoff_body(ctx.ma, %{"reason_code" => "other", "reason_text" => "scrapped"})
      doc = D.save!(ctx, body)
      assert doc["reason_code"] == "other" and doc["reason_text"] == "scrapped"

      before = D.written(ctx.schema)

      assert reason(
               D.request(
                 :post,
                 "/documents",
                 ctx.tok_a,
                 D.writeoff_body(ctx.ma, %{"reason_code" => "x"})
               ),
               422
             ) ==
               "reason_invalid"

      assert reason(
               D.request(
                 :post,
                 "/documents",
                 ctx.tok_a,
                 D.writeoff_body(ctx.ma, %{"reason_code" => "other"})
               ),
               422
             ) ==
               "reason_required"

      assert D.written(ctx.schema) == before
    end
  end

  describe "K3 issue refusals" do
    test "sides_equal, inactive masters and the location rules", ctx do
      m = ctx.ma
      to = D.place!(ctx.schema)
      ghost = Ecto.UUID.generate()

      refused!(
        ctx,
        D.change_body(m, %{
          "to_material_responsible_id" => m.employee,
          "to_actual_user_id" => m.employee2
        }),
        "sides_equal"
      )

      same_place = %{unit: m.unit, location: m.location, employee: to.employee}
      refused!(ctx, D.handover_body(m, same_place), "sides_equal")

      refused!(ctx, D.handover_body(m, %{to | unit: ghost}), "org_unit_not_active", %{
        "field" => "to_org_unit_id"
      })

      for {key, body} <- [
            {"from_material_responsible_id",
             D.change_body(m, %{"from_material_responsible_id" => ghost})},
            {"from_actual_user_id", D.change_body(m, %{"from_actual_user_id" => ghost})},
            {"to_material_responsible_id",
             D.change_body(m, %{"to_material_responsible_id" => ghost})},
            {"to_actual_user_id", D.change_body(m, %{"to_actual_user_id" => ghost})},
            {"material_responsible_id", D.writeoff_body(m, %{"material_responsible_id" => ghost})}
          ] do
        refused!(ctx, body, "employee_not_active", %{"field" => key})
      end

      # a location of the other place is not linked to the unit
      refused!(ctx, D.change_body(m, %{"location_id" => to.location}), "not_linked", %{
        "line_no" => 1
      })

      refused!(ctx, D.handover_body(m, %{to | location: m.location}), "not_linked", %{
        "side" => "to",
        "line_no" => 1
      })

      refused!(ctx, D.handover_body(m, to, %{"from_location_id" => to.location}), "not_linked", %{
        "side" => "from"
      })

      # a fixed card needs a location on each side, an intangible one must have none
      refused!(ctx, D.writeoff_body(m, %{"location_id" => ""}), "location_required", %{
        "field" => "location_id"
      })

      refused!(ctx, D.handover_body(m, %{to | location: ""}), "location_required", %{
        "side" => "to",
        "field" => "to_location_id"
      })

      intangible = [%{"asset_id" => m.intangible, "quantity" => "1"}]
      refused!(ctx, D.writeoff_body(m, %{"lines" => intangible}), "location_not_allowed")

      refused!(
        ctx,
        D.handover_body(m, to, %{"lines" => intangible, "from_location_id" => ""}),
        "location_not_allowed",
        %{"side" => "to"}
      )
    end

    test "line refusals and the event time", ctx do
      m = ctx.ma
      card = &[%{"asset_id" => &1, "quantity" => &2}]

      refused!(ctx, D.change_body(m, %{"lines" => card.(m.fixed, "2")}), "quantity_invalid", %{
        "line_no" => 1
      })

      refused!(ctx, D.writeoff_body(m, %{"lines" => card.(m.low, "1.5")}), "quantity_invalid")
      refused!(ctx, D.writeoff_body(m, %{"lines" => card.(m.low, "0")}), "quantity_invalid")

      refused!(
        ctx,
        D.change_body(m, %{"lines" => card.(Ecto.UUID.generate(), "1")}),
        "card_not_active"
      )

      refused!(
        ctx,
        D.writeoff_body(m, %{"lines" => card.(m.fixed, "1") ++ card.(m.fixed, "1")}),
        "duplicate_asset",
        %{"line_no" => 2}
      )

      retired = D.card!(ctx.schema, "fixed", m.unit)

      D.request(:post, "/cards/#{retired}/retire", ctx.tok_a, %{
        "idempotency_key" => Ecto.UUID.generate()
      })
      |> D.status!(200)

      refused!(ctx, D.change_body(m, %{"lines" => card.(retired, "1")}), "card_not_active")

      old = DateTime.utc_now() |> DateTime.add(-100 * 3600) |> DateTime.to_iso8601()
      soon = DateTime.utc_now() |> DateTime.add(3600) |> DateTime.to_iso8601()
      refused!(ctx, D.change_body(m, %{"event_time" => old}), "event_time_too_old")
      refused!(ctx, D.writeoff_body(m, %{"event_time" => soon}), "event_time_in_future")
    end

    test "a card whose unit differs, and a held fixed asset, are not refused for the new kinds",
         ctx do
      m = ctx.ma
      other = D.place!(ctx.schema)
      foreign_unit_card = D.card!(ctx.schema, "fixed", other.unit)

      body =
        D.writeoff_body(m, %{"lines" => [%{"asset_id" => foreign_unit_card, "quantity" => "1"}]})

      doc = D.issue!(ctx, body)
      assert doc["state"] == "issued"
    end
  end

  describe "REQ-777 the commission of the write off" do
    test "C1 the shape: the four keys, the required ones and the refusals", ctx do
      m = ctx.ma

      # the four keys are accepted by a write off
      doc = D.save!(ctx, D.writeoff_body(m, commission_body(m)))
      assert doc["commission_order_number"] == "12/2026"

      # a commission key alone needs the order number, the order date and the chair
      for {given, missing} <- [
            {%{"commission_chair_id" => m.employee}, "commission_order_number"},
            {%{"commission_order_number" => "12/2026"}, "commission_order_date"},
            {%{"commission_order_number" => "12/2026", "commission_order_date" => "2026-11-07"},
             "commission_chair_id"},
            {%{"commission_member_ids" => [m.employee2]}, "commission_order_number"}
          ] do
        refused_at_save!(
          ctx,
          D.writeoff_body(m, given),
          "field_required",
          %{"field" => missing}
        )
      end

      # a member list with a duplicate, a non-uuid item, more than 500 items or the chair.
      # The 501 members are DISTINCT ids, so the refusal is the size limit and not the duplicate
      # rule (a list of 501 copies of one id is refused either way and proves nothing).
      too_many = for _ <- 1..501, do: Ecto.UUID.generate()

      for members <- [
            [m.employee2, m.employee2],
            ["nope"],
            too_many,
            [m.employee]
          ] do
        refused_at_save!(
          ctx,
          D.writeoff_body(m, commission_body(m, %{"commission_member_ids" => members})),
          "field_invalid",
          %{"field" => "commission_member_ids"}
        )
      end

      # a date of 1999-12-31 or no date at all
      for date <- ["1999-12-31", "2026-13-01", "07.11.2026", "nope", 7] do
        refused_at_save!(
          ctx,
          D.writeoff_body(m, commission_body(m, %{"commission_order_date" => date})),
          "field_invalid",
          %{"field" => "commission_order_date"}
        )
      end

      # an order number that is empty or too long
      for number <- ["", String.duplicate("x", 101)] do
        refused_at_save!(
          ctx,
          D.writeoff_body(m, commission_body(m, %{"commission_order_number" => number})),
          "field_invalid",
          %{"field" => "commission_order_number"}
        )
      end

      # each of the four keys on its own is not allowed on another kind (the refusal names the key)
      for {kind, body} <- [
            {"commission", D.body(m)},
            {"change", D.change_body(m)},
            {"handover", D.handover_body(m, D.place!(ctx.schema))}
          ],
          {key, value} <- [
            {"commission_order_number", "12/2026"},
            {"commission_order_date", "2026-11-07"},
            {"commission_chair_id", m.employee},
            {"commission_member_ids", [m.employee2]}
          ] do
        refused_at_save!(
          ctx,
          Map.put(body, key, value),
          "field_not_allowed",
          %{"field" => key}
        )

        assert body["kind"] == kind
      end
    end

    test "C2 the view, the member rows and the whole-document replace", ctx do
      m = ctx.ma
      third = D.employee!(ctx.schema, m.unit)

      body =
        D.writeoff_body(m, commission_body(m, %{"commission_member_ids" => [m.employee2, third]}))

      doc = D.save!(ctx, body)

      assert doc["commission_order_number"] == "12/2026"
      assert doc["commission_order_date"] == "2026-11-07"
      assert doc["commission_chair_id"] == m.employee
      assert doc["commission_member_ids"] == Enum.sort([m.employee2, third])
      assert member_rows(ctx.schema) == 2

      # a replace without the commission keys removes the rows and the three header values
      replaced =
        Map.drop(
          body,
          ~w(commission_order_number commission_order_date commission_chair_id commission_member_ids)
        )

      again = D.request(:put, "/documents/#{doc["id"]}", ctx.tok_a, replaced) |> D.status!(200)

      refute Map.has_key?(again, "commission_order_number")
      refute Map.has_key?(again, "commission_order_date")
      refute Map.has_key?(again, "commission_chair_id")
      refute Map.has_key?(again, "commission_member_ids")
      assert member_rows(ctx.schema) == 0

      # a write off without a commission is unchanged: it carries no commission key at all
      plain = D.save!(ctx, D.writeoff_body(m))
      refute Map.has_key?(plain, "commission_chair_id")
      refute Map.has_key?(plain, "commission_member_ids")
    end

    test "C2b a discard takes the commission member rows with the draft", ctx do
      m = ctx.ma

      doc = D.save!(ctx, D.writeoff_body(m, commission_body(m)))
      assert member_rows(ctx.schema) == 1

      D.request(:delete, "/documents/#{doc["id"]}", ctx.tok_a) |> D.status!(204)

      assert member_rows(ctx.schema) == 0
    end

    test "C3 the issue: an inactive chair or member refuses it and issues nothing", ctx do
      m = ctx.ma
      third = D.employee!(ctx.schema, m.unit)

      {:ok, _} =
        Letflow.Modules.Org.retire_employee(ctx.schema, third, %{
          actor_id: Ecto.UUID.generate(),
          idempotency_key: Ecto.UUID.generate()
        })

      # the chair is retired
      refused!(
        ctx,
        D.writeoff_body(
          m,
          commission_body(m, %{
            "commission_chair_id" => third,
            "commission_member_ids" => [m.employee2]
          })
        ),
        "employee_not_active",
        %{"field" => "commission_chair_id"}
      )

      # a member is retired (the list holds an active member too, so a check that looks for ONE
      # inactive member would pass it)
      refused!(
        ctx,
        D.writeoff_body(
          m,
          commission_body(m, %{"commission_member_ids" => [m.employee2, third]})
        ),
        "employee_not_active",
        %{"field" => "commission_member_ids"}
      )
    end

    test "C4 the issued content holds the commission keys as the view shows them", ctx do
      m = ctx.ma
      third = D.employee!(ctx.schema, m.unit)

      body =
        D.writeoff_body(
          m,
          commission_body(m, %{"commission_member_ids" => [m.employee2, third]})
        )

      doc = D.issue!(ctx, body)
      assert doc["state"] == "issued"

      version = Letflow.Modules.Assets.Documents.Posting.issued(ctx.schema, doc["id"])
      header = version.content["header"]

      assert header["commission_order_number"] == "12/2026"
      assert header["commission_order_date"] == "2026-11-07"
      assert header["commission_chair_id"] == m.employee
      assert header["commission_member_ids"] == Enum.sort([m.employee2, third])

      assert doc["commission_order_number"] == header["commission_order_number"]
      assert doc["commission_member_ids"] == header["commission_member_ids"]
    end
  end

  describe "N1 INV-10 cross-tenant" do
    test "tenant B's masters are refused in tenant A and nothing is written", ctx do
      foreign = ctx.mb
      to = %{unit: foreign.unit, location: ctx.ma.location, employee: ctx.ma.employee}

      refused!(ctx, D.handover_body(ctx.ma, to), "org_unit_not_active", %{
        "field" => "to_org_unit_id"
      })

      refused!(
        ctx,
        D.handover_body(ctx.ma, %{
          to
          | unit: ctx.ma.unit,
            employee: foreign.employee,
            location: D.location!(ctx.schema, ctx.ma.unit)
        }),
        "employee_not_active",
        %{"field" => "to_material_responsible_id"}
      )

      refused!(
        ctx,
        D.writeoff_body(ctx.ma, %{"lines" => [%{"asset_id" => foreign.fixed, "quantity" => "1"}]}),
        "card_not_active"
      )

      before_b = D.written(ctx.b.schema_name)
      %{rows: [[n]]} = Repo.query!(~s|SELECT count(*) FROM "#{ctx.b.schema_name}".ledger_entry|)
      assert n == 0
      assert D.written(ctx.b.schema_name) == before_b
    end

    test "tenant B cannot read, replace, discard, issue or reverse A's new documents", ctx do
      for body <- bodies(ctx) do
        id = D.save!(ctx, body)["id"]
        before = D.written(ctx.b.schema_name)

        for {m, p, b} <- [
              {:get, "/documents/#{id}", nil},
              {:put, "/documents/#{id}", D.writeoff_body(ctx.mb)},
              {:delete, "/documents/#{id}", nil},
              {:post, "/documents/#{id}/issue", nil},
              {:post, "/documents/#{id}/reverse", %{"reason_code" => "wrong_document"}}
            ] do
          D.request(m, p, ctx.tok_b, b) |> D.status!(404)
        end

        assert D.written(ctx.b.schema_name) == before
        assert D.get!(ctx, id)["state"] == "draft"
      end
    end
  end

  describe "S1 scope" do
    test "a scoped TENANT_ADMIN cannot save, issue or reverse the new kinds", ctx do
      t = S.tenant!("ast-ds", ctx.names.s, install: false)
      {:ok, _} = Letflow.Entities.EventTypes.seed!(t.schema_name)
      on_exit(fn -> S.drop_pack_rows!(t.tenant_id) end)

      for m <- ["org", "catalog_items", "locations", "codes", "stock", "assets"] do
        {:ok, _} =
          Installs.install(m, Ecto.UUID.generate(),
            prefix: t.schema_name,
            rationale: "test: REQ-753"
          )
      end

      scoped = S.token(ctx, :s, ["TENANT_ADMIN"], sub: "scoped-kinds")
      D.request(:get, "/documents", scoped)

      user =
        Repo.one!(from(u in User, where: u.username == "scoped-kinds"), prefix: t.schema_name)

      _ =
        RSG.raw_delete_rows!(
          t.schema_name,
          RSG.group_of!(t.schema_name, "TENANT_ADMIN"),
          "TENANT_ADMIN"
        )

      :ok = RSG.raw_user_row!(t.schema_name, user.id, "TENANT_ADMIN", RSG.node!(t.schema_name))

      before = D.written(t.schema_name)

      for body <- bodies(ctx) do
        id = Ecto.UUID.generate()
        first = D.request(:post, "/documents", scoped, body) |> D.status!(404) |> strip()

        for {method, path, b} <- [
              {:post, "/documents/#{id}/issue", nil},
              {:post, "/documents/#{id}/reverse", %{"reason_code" => "wrong_document"}}
            ] do
          assert D.request(method, path, scoped, b) |> D.status!(404) |> strip() == first
        end
      end

      assert D.written(t.schema_name) == before
      %{rows: [[n]]} = Repo.query!(~s|SELECT count(*) FROM "#{t.schema_name}".ledger_entry|)
      assert n == 0
    end
  end
end

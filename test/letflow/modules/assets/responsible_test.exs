Code.require_file("documents_fixture.exs", __DIR__)

defmodule Letflow.Modules.Assets.ResponsibleTest do
  @moduledoc """
  REQ-754 criterion 3 (tests R-RESP-1..R-RESP-5): the recipient of the expiry reminder --
  `Letflow.Modules.Assets.Responsible.employee_id/2`, the to side of the card's latest posted, not
  reversed commission, change or hand over. A card that is not in the register (never commissioned,
  or written off) has no responsible employee, so no reminder goes out.

  The documents are created, issued and posted through the REAL document routes (rule D-098): the
  records and the posting marks the lookup reads are the ones the module itself writes. The
  reversed mark of R-RESP-3 is written by the fixture (`mark_reversed!/4`), the same row the
  reversal handler writes (the reversal itself is proved by
  `test/letflow/modules/assets/kinds_posting_test.exs`). Committed tenants, Sandbox `:auto`,
  `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.AssetsDocsFixture, as: D
  alias Letflow.Modules.Assets.Reminders
  alias Letflow.Modules.Assets.Responsible
  alias Letflow.Modules.Org.People
  alias Letflow.Notifications.Delivery
  alias Letflow.Support.TokenMintFixture

  @moduletag timeout: 300_000

  @now ~U[2026-11-10 08:00:00Z]

  setup do
    old = Application.get_env(:letflow, :asset_notifications_enabled)
    Application.put_env(:letflow, :asset_notifications_enabled, true)

    on_exit(fn ->
      if old == nil,
        do: Application.delete_env(:letflow, :asset_notifications_enabled),
        else: Application.put_env(:letflow, :asset_notifications_enabled, old)
    end)

    ctx = D.setup!([:a, :b])
    {:ok, ctx}
  end

  defp opts, do: %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}

  # An active employee of the unit with a Letflow user: the recipient of the reminder.
  defp employee!(schema, unit) do
    user = TokenMintFixture.role_holder!(schema, ["TASK_WORKER"])

    {:ok, e} =
      People.create_employee(
        schema,
        %{
          "code" => "R#{System.unique_integer([:positive])}",
          "full_name" => "Responsible Person",
          "org_unit_id" => unit,
          "user_id" => user.id
        },
        opts()
      )

    %{employee: e["record_id"], user: user.id}
  end

  defp card!(schema, unit) do
    D.card!(schema, "intangible", unit, %{"valid_until" => "2026-11-13"})
  end

  # A commission of one intangible card: no location (the rule of the kind), the given employee as
  # the material responsible, no actual user (the empty one is the absent one).
  defp commission_body(m, card_id, employee_id) do
    D.body(m, %{
      "location_id" => "",
      "actual_user_id" => "",
      "material_responsible_id" => employee_id,
      "lines" => [%{"asset_id" => card_id, "quantity" => "1"}]
    })
  end

  defp change_body(m, card_id, from_employee, to_employee) do
    %{
      "kind" => "change",
      "org_unit_id" => m.unit,
      "location_id" => "",
      "from_material_responsible_id" => from_employee,
      "from_actual_user_id" => "",
      "to_material_responsible_id" => to_employee,
      "to_actual_user_id" => "",
      "event_time" => DateTime.to_iso8601(DateTime.utc_now()),
      "lines" => [%{"asset_id" => card_id, "quantity" => "1"}]
    }
  end

  defp handover_body(m, card_id, from_employee, to) do
    %{
      "kind" => "handover",
      "org_unit_id" => m.unit,
      "from_location_id" => "",
      "from_material_responsible_id" => from_employee,
      "from_actual_user_id" => "",
      "to_org_unit_id" => to.unit,
      "to_location_id" => "",
      "to_material_responsible_id" => to.employee,
      "to_actual_user_id" => "",
      "event_time" => DateTime.to_iso8601(DateTime.utc_now()),
      "lines" => [%{"asset_id" => card_id, "quantity" => "1"}]
    }
  end

  defp writeoff_body(m, card_id, employee_id) do
    D.writeoff_body(m, %{
      "location_id" => "",
      "actual_user_id" => "",
      "material_responsible_id" => employee_id,
      "lines" => [%{"asset_id" => card_id, "quantity" => "1"}]
    })
  end

  defp deliveries(schema) do
    Repo.all(from(d in Delivery, where: d.template_key == "asset_expiry_reminder"),
      prefix: schema
    )
  end

  test "R-RESP-1 the to side of the latest live document is the responsible employee", ctx do
    m = ctx.ma
    first = employee!(ctx.schema, m.unit)
    second = employee!(ctx.schema, m.unit)
    card = card!(ctx.schema, m.unit)

    # a card that is not in the register has no responsible employee
    assert Responsible.employee_id(ctx.schema, card) == :none

    doc = D.issue!(ctx, commission_body(m, card, first.employee))

    # issued but not posted: the card is not in the register yet
    assert Responsible.employee_id(ctx.schema, card) == :none

    D.run_task!(ctx, doc["id"])
    assert Responsible.employee_id(ctx.schema, card) == {:ok, first.employee}

    # a change moves the responsible person: its to side is the new one
    change = D.issue!(ctx, change_body(m, card, first.employee, second.employee))
    D.run_task!(ctx, change["id"])
    assert Responsible.employee_id(ctx.schema, card) == {:ok, second.employee}
  end

  test "R-RESP-2 a hand over names the responsible of the place it moves the card to", ctx do
    m = ctx.ma
    first = employee!(ctx.schema, m.unit)
    to = D.place!(ctx.schema, "LE2")
    card = card!(ctx.schema, m.unit)

    doc = D.issue!(ctx, commission_body(m, card, first.employee))
    D.run_task!(ctx, doc["id"])

    handover = D.issue!(ctx, handover_body(m, card, first.employee, to))
    D.run_task!(ctx, handover["id"])
    assert Responsible.employee_id(ctx.schema, card) == {:ok, to.employee}
  end

  test "R-RESP-3 a card that is not in the register has no responsible employee", ctx do
    m = ctx.ma
    emp = employee!(ctx.schema, m.unit)

    # never commissioned
    lonely = card!(ctx.schema, m.unit)
    assert Responsible.employee_id(ctx.schema, lonely) == :none

    # a reversed commission does not hold the card
    reversed_card = card!(ctx.schema, m.unit)
    doc = D.issue!(ctx, commission_body(m, reversed_card, emp.employee))
    D.run_task!(ctx, doc["id"])
    assert Responsible.employee_id(ctx.schema, reversed_card) == {:ok, emp.employee}
    D.mark_reversed!(ctx, doc["id"], "assets_commission", m.unit)
    assert Responsible.employee_id(ctx.schema, reversed_card) == :none

    # a write off takes the card out of the register
    written_off = card!(ctx.schema, m.unit)
    doc2 = D.issue!(ctx, commission_body(m, written_off, emp.employee))
    D.run_task!(ctx, doc2["id"])
    assert Responsible.employee_id(ctx.schema, written_off) == {:ok, emp.employee}

    off = D.issue!(ctx, writeoff_body(m, written_off, emp.employee))
    D.run_task!(ctx, off["id"])
    assert Responsible.employee_id(ctx.schema, written_off) == :none
  end

  test "R-RESP-4 the sweep finds the recipient by itself and writes one mail", ctx do
    m = ctx.ma
    emp = employee!(ctx.schema, m.unit)
    card = card!(ctx.schema, m.unit)

    doc = D.issue!(ctx, commission_body(m, card, emp.employee))
    D.run_task!(ctx, doc["id"])

    assert :ok = Reminders.send_reminders(ctx.schema, @now)
    assert [row] = deliveries(ctx.schema)
    assert row.template_key == "asset_expiry_reminder"
    assert row.recipient_user_id == emp.user
  end

  test "R-RESP-5 the card of another tenant is not found", ctx do
    b = D.tenant_b!(ctx)
    m = ctx.ma
    emp = employee!(ctx.schema, m.unit)
    card = card!(ctx.schema, m.unit)

    doc = D.issue!(ctx, commission_body(m, card, emp.employee))
    D.run_task!(ctx, doc["id"])

    assert Responsible.employee_id(ctx.schema, card) == {:ok, emp.employee}
    assert Responsible.employee_id(b.b.schema_name, card) == :none
  end
end

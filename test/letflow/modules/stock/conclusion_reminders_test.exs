Code.require_file("stock_fixture.exs", __DIR__)
Code.require_file("documents_fixture.exs", __DIR__)
Code.require_file("posting_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.ConclusionRemindersTest do
  @moduledoc """
  T-4606 / BP-STOCK-58 slice S9 (`docs/bp/stock/conclusions.md` section 6): the expiry warning of
  the import and export conclusion register -- the window of the company, one mail per recipient,
  the guard against a second mail, a changed end date, a cancelled conclusion, a company that named
  nobody, a tenant without the stock module and the isolation of one tenant from another.

  `async: false` (committed tenants). The clock is passed explicitly, never read from the machine.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.Record.Latest
  alias Letflow.Identity
  alias Letflow.Identity.Tenant
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.Stock.ConclusionReads
  alias Letflow.Modules.Stock.ConclusionReminders, as: Reminders
  alias Letflow.Modules.Stock.Conclusions
  alias Letflow.NotificationTemplates
  alias Letflow.Notifications.Delivery
  alias Letflow.Repo
  alias Letflow.StockPostingFixture, as: P
  alias Letflow.Support.TokenMintFixture
  alias Letflow.TenantFixture

  @moduletag timeout: 300_000

  @now ~U[2026-12-16 08:00:00Z]
  @today ~D[2026-12-16]

  setup do
    ctx = P.setup!([:a, :b])
    Map.merge(ctx, P.tenant_b!(ctx))
  end

  defp day(offset), do: @today |> Date.add(offset) |> Date.to_iso8601()

  defp actor, do: Ecto.UUID.generate()

  defp user!(schema, attrs \\ []),
    do: TokenMintFixture.role_holder!(schema, ["TASK_WORKER"], attrs)

  defp rows(schema) do
    Repo.all(
      from(d in Delivery, where: d.template_key == "stock_conclusion_expiry"),
      prefix: schema
    )
  end

  # The company's own settings: the window in days and the users to warn.
  defp settings!(tenant, days, user_ids) do
    record = tenant.tenant

    {:ok, _tenant} =
      Identity.update_tenant_settings(record.slug, %{
        "settings" =>
          Map.merge(record.settings || %{}, %{
            "stock.conclusion_warning_days" => days,
            "stock.conclusion_warning_user_ids" => user_ids
          })
      })
  end

  # A registered conclusion of the company: created as a draft and registered.
  defp conclusion!(tenant, masters, number, extra \\ %{}) do
    body =
      Map.merge(
        %{
          "number" => number,
          "conclusion_date" => "2026-03-05",
          "kind" => "export",
          "tnved_code" => "8471300000",
          "valid_from" => day(-10),
          "valid_to" => day(10),
          "items" => [masters.item]
        },
        extra
      )

    {:ok, view} = Conclusions.create(tenant.schema_name, body, actor())
    {:ok, view} = Conclusions.register(tenant.schema_name, view["id"], %{}, actor())
    view
  end

  test "S9-WIN-1: the window is today..today+N, both ends inclusive", ctx do
    user = user!(ctx.schema)
    settings!(ctx.a, 30, [user.id])

    due_today = conclusion!(ctx.a, ctx.ma, "TH-1", %{"valid_to" => day(0)})
    due_edge = conclusion!(ctx.a, ctx.ma, "TH-2", %{"valid_to" => day(30)})
    _late = conclusion!(ctx.a, ctx.ma, "TH-3", %{"valid_to" => day(31)})
    _past = conclusion!(ctx.a, ctx.ma, "TH-4", %{"valid_to" => day(-1)})

    assert :ok = Reminders.send_reminders(ctx.schema, @now)

    refs = rows(ctx.schema) |> Enum.map(& &1.trigger_ref) |> Enum.sort()

    assert refs ==
             Enum.sort([
               Reminders.trigger_ref(due_today["id"], day(0), user.id),
               Reminders.trigger_ref(due_edge["id"], day(30), user.id)
             ])
  end

  test "S9-WIN-2: the window is the company's own setting, 30 days without one", ctx do
    user = user!(ctx.schema)
    due = conclusion!(ctx.a, ctx.ma, "TH-10", %{"valid_to" => day(45)})

    # no setting at all: the default window of 30 days does not reach a conclusion of 45 days
    assert :ok = Reminders.send_reminders(ctx.schema, @now)
    assert rows(ctx.schema) == []

    settings!(ctx.a, 60, [user.id])
    assert ConclusionReads.warning_days(ctx.schema) == 60

    assert :ok = Reminders.send_reminders(ctx.schema, @now)
    assert [%{trigger_ref: ref}] = rows(ctx.schema)
    assert ref == Reminders.trigger_ref(due["id"], day(45), user.id)
  end

  test "S9-WIN-3: a conclusion that has not started yet is not warned about", ctx do
    user = user!(ctx.schema)
    settings!(ctx.a, 30, [user.id])
    conclusion!(ctx.a, ctx.ma, "TH-11", %{"valid_from" => day(5), "valid_to" => day(20)})

    assert :ok = Reminders.send_reminders(ctx.schema, @now)
    assert rows(ctx.schema) == []
  end

  test "S9-REC-1: every user the company named gets one mail", ctx do
    one = user!(ctx.schema)
    two = user!(ctx.schema)
    settings!(ctx.a, 30, [one.id, two.id])
    conclusion!(ctx.a, ctx.ma, "TH-20")

    assert :ok = Reminders.send_reminders(ctx.schema, @now)

    mails = rows(ctx.schema)
    assert length(mails) == 2
    assert mails |> Enum.map(& &1.recipient_user_id) |> Enum.sort() == Enum.sort([one.id, two.id])
    assert mails |> Enum.map(& &1.trigger_ref) |> Enum.uniq() |> length() == 2

    assert Enum.all?(
             mails,
             &(&1.template_key == "stock_conclusion_expiry" and &1.status == "sent")
           )
  end

  test "S9-REC-2: a user the company does not have is logged, not mailed", ctx do
    settings!(ctx.a, 30, [Ecto.UUID.generate()])
    conclusion!(ctx.a, ctx.ma, "TH-21")

    assert :ok = Reminders.send_reminders(ctx.schema, @now)

    # no such user of this company: the delivery log says the recipient has no address
    assert [%{status: "skipped", reason: "no_email"}] = rows(ctx.schema)
  end

  test "S9-REC-3: a user the company deactivated is not warned any more", ctx do
    active = user!(ctx.schema)
    leaver = user!(ctx.schema, status: :inactive)
    settings!(ctx.a, 30, [active.id, leaver.id])
    conclusion!(ctx.a, ctx.ma, "TH-22")

    assert :ok = Reminders.send_reminders(ctx.schema, @now)

    # the leaver keeps no mail and no row: the mail carries the name of the conclusion, its TN VED
    # code and the end date of the company's register
    assert [%{recipient_user_id: recipient, status: "sent"}] = rows(ctx.schema)
    assert recipient == active.id
    refute recipient == leaver.id
  end

  test "S9-REC-4: a company that named only deactivated users is warned nobody", ctx do
    leaver = user!(ctx.schema, status: :inactive)
    settings!(ctx.a, 30, [leaver.id])
    conclusion!(ctx.a, ctx.ma, "TH-23")

    assert :ok = Reminders.send_reminders(ctx.schema, @now)
    assert rows(ctx.schema) == []
  end

  test "S9-DUP-1: a second sweep sends no second mail", ctx do
    user = user!(ctx.schema)
    settings!(ctx.a, 30, [user.id])
    conclusion!(ctx.a, ctx.ma, "TH-30")

    assert :ok = Reminders.send_reminders(ctx.schema, @now)
    assert :ok = Reminders.send_reminders(ctx.schema, @now)
    assert :ok = Reminders.send_reminders(ctx.schema, DateTime.add(@now, 86_400))

    assert length(rows(ctx.schema)) == 1
  end

  test "S9-DUP-2: the guard key holds the conclusion, its end date and the recipient", ctx do
    one = user!(ctx.schema)
    two = user!(ctx.schema)
    c = conclusion!(ctx.a, ctx.ma, "TH-31")

    ref = Reminders.trigger_ref(c["id"], day(10), one.id)
    assert ref == Reminders.trigger_ref(c["id"], day(10), one.id)
    refute ref == Reminders.trigger_ref(c["id"], day(11), one.id)
    refute ref == Reminders.trigger_ref(c["id"], day(10), two.id)
    refute ref == Reminders.trigger_ref(Ecto.UUID.generate(), day(10), one.id)
  end

  test "S9-DUP-3: a changed end date warns again", ctx do
    user = user!(ctx.schema)
    settings!(ctx.a, 30, [user.id])
    c = conclusion!(ctx.a, ctx.ma, "TH-32", %{"valid_to" => day(10)})

    assert :ok = Reminders.send_reminders(ctx.schema, @now)
    assert [%{trigger_ref: first}] = rows(ctx.schema)

    # The platform offers no way to change the end date of a registered conclusion (the design's
    # section 4: a registered conclusion is not edited, it is cancelled and entered again), so the
    # stored row is written directly to prove that the guard keys on the end date.
    move_end_date!(ctx, c["id"], day(20))

    assert :ok = Reminders.send_reminders(ctx.schema, @now)

    refs = rows(ctx.schema) |> Enum.map(& &1.trigger_ref)
    assert length(refs) == 2
    assert Reminders.trigger_ref(c["id"], day(20), user.id) in refs
    refute first == Reminders.trigger_ref(c["id"], day(20), user.id)
  end

  test "S9-CAN-1: a cancelled conclusion sends nothing", ctx do
    user = user!(ctx.schema)
    settings!(ctx.a, 30, [user.id])
    cancelled = conclusion!(ctx.a, ctx.ma, "TH-40")

    {:ok, _view} =
      Conclusions.cancel(
        ctx.schema,
        cancelled["id"],
        %{"reason" => "issued in its place"},
        actor()
      )

    assert :ok = Reminders.send_reminders(ctx.schema, @now)
    assert rows(ctx.schema) == []
  end

  test "S9-NOBODY-1: a company that named nobody is warned nobody", ctx do
    settings!(ctx.a, 30, [])
    conclusion!(ctx.a, ctx.ma, "TH-50")

    assert :ok = Reminders.send_reminders(ctx.schema, @now)
    assert rows(ctx.schema) == []
  end

  test "S9-NOBODY-2: a company that set no recipients at all is warned nobody", ctx do
    conclusion!(ctx.a, ctx.ma, "TH-51")

    assert :ok = Reminders.send_reminders(ctx.schema, @now)
    assert rows(ctx.schema) == []
  end

  test "S9-NOINST-1: a tenant without the stock module is skipped", _ctx do
    plain = TenantFixture.provisioned_tenant!(slug_prefix: "t4606-plain")

    assert :ok = Reminders.sweep(plain.schema_name)
    assert rows(plain.schema_name) == []
  end

  test "S9-SWEEP-1: the entry point of the Poller warns a tenant with stock installed", ctx do
    user = user!(ctx.schema)
    settings!(ctx.a, 30, [user.id])
    due_now!(ctx.a, ctx.ma, "TH-70")

    # the real clock of the sweep, not the fake clock of the other tests
    assert :ok = Reminders.sweep(ctx.schema)
    assert length(rows(ctx.schema)) == 1
  end

  test "S9-SWEEP-2: the catalog reaches the sweep -- the path the Poller takes", ctx do
    user = user!(ctx.schema)
    settings!(ctx.a, 30, [user.id])
    due_now!(ctx.a, ctx.ma, "TH-71")

    assert :ok = Catalog.stock_conclusion_expiry_sweep(ctx.schema)
    assert length(rows(ctx.schema)) == 1
  end

  test "S9-ISO-1: a sweep of one tenant touches only that tenant", ctx do
    a_user = user!(ctx.schema)
    b_user = user!(ctx.b.schema_name)
    settings!(ctx.a, 30, [a_user.id])
    settings!(ctx.b, 30, [b_user.id])
    conclusion!(ctx.a, ctx.ma, "TH-60")
    conclusion!(ctx.b, ctx.mb, "TH-61")

    assert :ok = Reminders.send_reminders(ctx.schema, @now)
    assert length(rows(ctx.schema)) == 1
    assert rows(ctx.b.schema_name) == []

    assert :ok = Reminders.send_reminders(ctx.b.schema_name, @now)
    assert length(rows(ctx.b.schema_name)) == 1
  end

  test "S9-MAIL-1: the mail carries the conclusion, its code and the end date", ctx do
    fields = %{
      "name" => "TH-70 от 05.03.2026",
      "kind" => "export",
      "tnved_code" => "8471300000"
    }

    values = Reminders.values(fields, Date.add(@today, 30), Repo.get!(Tenant, ctx.a.tenant_id))
    assert values["conclusion_name"] == "TH-70 от 05.03.2026"
    assert values["tnved_code"] == "8471300000"
    assert values["expiry_date"] == day(30)
    assert values["conclusion_kind"] == "export"

    for locale <- ~w(en ru kk) do
      {:ok, %{subject: subject, body: body}} =
        NotificationTemplates.preview(
          ctx.schema,
          "stock_conclusion_expiry",
          locale,
          nil,
          nil,
          values
        )

      assert subject =~ "TH-70 от 05.03.2026"
      assert body =~ "8471300000"
      assert body =~ day(30)
    end
  end

  test "S9-PAGE-1: more conclusions than one page are all warned of, each one once", ctx do
    user = user!(ctx.schema)
    settings!(ctx.a, 30, [user.id])

    one = conclusion!(ctx.a, ctx.ma, "TH-80")
    written = fill_window!(ctx, one["id"], 200)

    assert :ok = Reminders.send_reminders(ctx.schema, @now)

    # 201 conclusions end inside the window: the second page is not lost and nothing is warned twice
    expected =
      Enum.map(written, fn {id, valid_to} -> Reminders.trigger_ref(id, valid_to, user.id) end) ++
        [Reminders.trigger_ref(one["id"], day(10), user.id)]

    refs = rows(ctx.schema) |> Enum.map(& &1.trigger_ref) |> Enum.sort()
    assert length(refs) == 201
    assert refs == Enum.sort(expected)
  end

  test "S9-MAIL-2: the kind word is written in the language of the company's mail", ctx do
    tenant = Repo.get!(Tenant, ctx.a.tenant_id)
    date = Date.add(@today, 30)
    export = %{"name" => "TH-70 от 05.03.2026", "kind" => "export", "tnved_code" => "8471300000"}
    import = Map.put(export, "kind", "import")

    for {locale, export_word, import_word} <- [
          {"en", "export", "import"},
          {"ru", "вывоз", "ввоз"},
          {"kk", "әкету", "әкелу"}
        ] do
      company = %{tenant | settings: Map.put(tenant.settings || %{}, "default_locale", locale)}

      assert Reminders.values(export, date, company)["conclusion_kind"] == export_word
      assert Reminders.values(import, date, company)["conclusion_kind"] == import_word
    end
  end

  test "S9-NEVER-1: a prefix that names no tenant warns nobody and never raises", _ctx do
    assert :ok = Reminders.send_reminders("no_such_schema", @now)
    assert :ok = Reminders.sweep("no_such_schema")
  end

  # A conclusion of the real-clock tests: its dates are relative to the machine's today, so the
  # test does not depend on the day it runs.
  defp due_now!(tenant, masters, number) do
    today = Date.utc_today()

    conclusion!(tenant, masters, number, %{
      "conclusion_date" => Date.to_iso8601(today),
      "valid_from" => Date.to_iso8601(Date.add(today, -5)),
      "valid_to" => Date.to_iso8601(Date.add(today, 5))
    })
  end

  # `count` more registered conclusions ending inside the window, written straight into the
  # projection table: `count` create+register round trips through the write API would take
  # minutes, and the sweep reads the projection only (the write path is S2's own test). Returns
  # the {record id, end date} of every row written.
  defp fill_window!(ctx, source_id, count) do
    source =
      Repo.one!(
        from(r in Latest,
          where: r.entity_type == "stock_conclusion" and r.record_id == ^source_id
        ),
        prefix: ctx.schema
      )

    now = DateTime.utc_now()

    written =
      for i <- 1..count do
        record_id = Ecto.UUID.generate()
        valid_to = day(rem(i, 30) + 1)

        %{
          id: Ecto.UUID.generate(),
          entity_type: "stock_conclusion",
          record_id: record_id,
          field_values:
            source.field_values
            |> Map.put("number", "TH-B#{i}")
            |> Map.put("valid_to", valid_to),
          deleted: false,
          entity_def_version: source.entity_def_version,
          last_event_global_seq: source.last_event_global_seq,
          inserted_at: now,
          updated_at: now
        }
      end

    Repo.insert_all(Latest, written, prefix: ctx.schema)

    Enum.map(written, fn row -> {row.record_id, row.field_values["valid_to"]} end)
  end

  # The stored end date of a registered conclusion, written directly: the platform offers no path
  # to change it (the design's section 4).
  defp move_end_date!(ctx, id, date) do
    row =
      Repo.one!(
        from(r in Latest, where: r.entity_type == "stock_conclusion" and r.record_id == ^id),
        prefix: ctx.schema
      )

    {1, _} =
      Repo.update_all(
        from(r in Latest, where: r.record_id == ^id),
        [set: [field_values: Map.put(row.field_values, "valid_to", date)]],
        prefix: ctx.schema
      )
  end
end

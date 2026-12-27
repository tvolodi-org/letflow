Code.require_file("../modules/assets/assets_fixture.exs", __DIR__)

defmodule Letflow.Scheduler.ModuleReminderSweepTest do
  @moduledoc """
  REQ-754 criterion 2 (tests H-1..H-6): the generic per-tenant reminder hook,
  `Letflow.Scheduler.ModuleReminderSweep`.

  The hook calls the reminder function a module declares in its manifest as
  `function(prefix, now)`. The assets module declares
  `Letflow.Modules.Assets.Reminders.sweep/2` (the manifest key `:reminder_function`), whose own
  flag and install check stay inside the module -- the behaviour of the reminder itself is proved
  by `test/letflow/modules/assets/reminders_test.exs`, which this change leaves untouched.

  `async: false`: real committed tenants. `now` is passed explicitly (fake clock).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import ExUnit.CaptureLog

  alias Letflow.AssetsFixture, as: Fx
  alias Letflow.Modules.Assets.Cards
  alias Letflow.Modules.Assets.Reminders
  alias Letflow.Modules.Installs
  alias Letflow.Modules.Org.People
  alias Letflow.Modules.TenantModule
  alias Letflow.Notifications.Delivery
  alias Letflow.Scheduler.ModuleReminderSweep
  alias Letflow.Support.TokenMintFixture

  @now ~U[2026-11-10 08:00:00Z]

  # The hook calls the module's function as `function(prefix, now)`. The assets module's own seam
  # (`responsible_fun:`) sits one argument deeper, in `send_reminders/3`, so the bridge below is
  # that same function with the seam the module's own test uses: the rows the hook produces are
  # the rows the module produces -- the same fixtures and the same assertions as
  # `test/letflow/modules/assets/reminders_test.exs`.
  defmodule AssetsBridge do
    @moduledoc false

    def remind(prefix, now) do
      fun = Process.get(:responsible_fun) || fn _prefix, _card_id -> :none end
      Reminders.send_reminders(prefix, now, responsible_fun: fun)
    end
  end

  defmodule RaisingReminder do
    @moduledoc false

    def remind(prefix, now) do
      send(self(), {:raised, prefix, now})
      raise "reminder boom"
    end
  end

  setup do
    old = Application.get_env(:letflow, :asset_notifications_enabled)
    Application.put_env(:letflow, :asset_notifications_enabled, true)

    on_exit(fn ->
      if old == nil,
        do: Application.delete_env(:letflow, :asset_notifications_enabled),
        else: Application.put_env(:letflow, :asset_notifications_enabled, old)
    end)

    fx = Fx.installed_tenant!("c12-hook")
    {:ok, fx: fx, schema: fx.schema_name}
  end

  defp lead!(schema, days) do
    {:ok, _} =
      Installs.put_settings("assets", %{"expiry_reminder_lead_days" => days}, prefix: schema)
  end

  defp opts, do: %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()}

  defp unit!(schema), do: Letflow.OrgFixture.unit_id!(schema)

  defp card!(schema, n, extra) do
    attrs =
      Map.merge(
        %{
          "inventory_number" => "C12-H#{n}",
          "name" => "Licence #{n}",
          "kind" => "intangible",
          "org_unit_id" => unit!(schema)
        },
        extra
      )

    {:ok, card} = Cards.create_card(schema, attrs, Map.put(opts(), :holder_source, :import))
    card
  end

  defp employee!(schema, user_id) do
    attrs = %{
      "code" => "EH#{System.unique_integer([:positive])}",
      "full_name" => "Resp Person",
      "org_unit_id" => unit!(schema)
    }

    attrs = if user_id, do: Map.put(attrs, "user_id", user_id), else: attrs
    {:ok, e} = People.create_employee(schema, attrs, opts())
    e["record_id"]
  end

  defp user!(schema), do: TokenMintFixture.role_holder!(schema, ["TASK_WORKER"]).id

  defp rows(schema),
    do:
      Repo.all(from(d in Delivery, where: d.template_key == "asset_expiry_reminder"),
        prefix: schema
      )

  defp date(offset), do: @now |> DateTime.to_date() |> Date.add(offset) |> Date.to_iso8601()

  # A resolver that records the module ids it was asked about and answers nothing.
  defp recorder(_ids) do
    fn module_id ->
      send(self(), {:asked, module_id})
      {:error, :not_found}
    end
  end

  test "H-1: the hook runs the module's own function through the manifest (the real path)", %{
    schema: s
  } do
    lead!(s, 30)
    card!(s, 1, %{"valid_until" => date(3)})

    # the real path: the default resolver reads the manifest of the assets module and the hook
    # calls the function that manifest names. The module's own line -- the schema, the clock and
    # the window it worked on -- is the evidence that the function ran: a hook that never called it
    # logs nothing, and the module's default seam (:none) writes no delivery row either way, so
    # the row count alone cannot tell the two apart.
    log =
      capture_log(fn ->
        assert :ok = ModuleReminderSweep.run(s, @now)
      end)

    assert log =~ "asset expiry reminder sweep"
    assert log =~ "schema=#{s}"
    assert log =~ "now=2026-11-10 08:00:00Z"
    assert log =~ "due_cards=1"
  end

  test "H-2: the reminder through the hook delivers exactly what the module delivers", %{
    schema: s
  } do
    lead!(s, 30)
    uid = user!(s)
    emp = employee!(s, uid)
    card = card!(s, 1, %{"valid_until" => date(3)})
    Process.put(:responsible_fun, fn _prefix, _card_id -> {:ok, emp} end)

    resolver = fn
      "assets" -> {:ok, {AssetsBridge, :remind}}
      _other -> {:error, :not_found}
    end

    assert :ok = ModuleReminderSweep.run(s, @now, reminder_function: resolver)

    assert [row] = rows(s)
    assert row.recipient_user_id == uid
    assert row.template_key == "asset_expiry_reminder"

    assert row.trigger_ref ==
             Reminders.trigger_ref(card["record_id"], Date.add(~D[2026-11-10], 3))

    # the idempotency of the module: a second pass sends nothing, a renewed date sends once more
    assert :ok = ModuleReminderSweep.run(s, @now, reminder_function: resolver)
    assert length(rows(s)) == 1

    {:ok, _} = Cards.update_card(s, card["record_id"], %{"valid_until" => date(10)}, opts())
    assert :ok = ModuleReminderSweep.run(s, @now, reminder_function: resolver)
    assert length(rows(s)) == 2
  end

  test "H-3: the hook asks only for the modules installed and active in the tenant", %{schema: s} do
    resolver = recorder([])

    assert :ok = ModuleReminderSweep.run(s, @now, reminder_function: resolver)

    asked =
      Stream.repeatedly(fn ->
        receive do
          {:asked, id} -> id
        after
          0 -> nil
        end
      end)
      |> Enum.take_while(&(&1 != nil))
      |> Enum.sort()

    assert asked == ["assets", "catalog_items", "codes", "locations", "org", "stock"]

    # a tenant without any module installed is asked about nothing
    plain = Fx.provisioned_tenant!("c12-hookplain").schema_name
    assert :ok = ModuleReminderSweep.run(plain, @now, reminder_function: recorder([]))
    refute_received {:asked, _}

    # a module whose row is soft uninstalled is not asked about either
    Repo.update_all(
      from(t in TenantModule, where: t.module_id == "assets"),
      [set: [status: :uninstalled]],
      prefix: s
    )

    assert :ok = ModuleReminderSweep.run(s, @now, reminder_function: recorder([]))
    refute_received {:asked, "assets"}
  end

  test "H-4: a raising function is logged and does not stop the sweep or the next tenant", %{
    schema: s
  } do
    other = Fx.installed_tenant!("c12-hookb").schema_name
    now = @now

    resolver = fn
      "assets" ->
        {:ok, {RaisingReminder, :remind}}

      other_module_id ->
        send(self(), {:asked, other_module_id})
        {:error, :not_found}
    end

    log =
      capture_log(fn ->
        assert :ok = ModuleReminderSweep.run(s, @now, reminder_function: resolver)
        assert :ok = ModuleReminderSweep.run(other, @now, reminder_function: resolver)
      end)

    # the failure is logged, and the sweep went on: the modules after the raising one were still
    # asked, and the next tenant was swept too
    assert log =~ "module reminder function failed"
    assert_received {:raised, ^s, ^now}
    assert_received {:raised, ^other, ^now}
    assert_received {:asked, "catalog_items"}
  end

  test "H-5: the sweep runs at most once per hour" do
    assert ModuleReminderSweep.due?(nil, @now)
    assert ModuleReminderSweep.due?(DateTime.add(@now, -3_600), @now)
    refute ModuleReminderSweep.due?(DateTime.add(@now, -3_599), @now)
    refute ModuleReminderSweep.due?(@now, @now)
  end

  test "H-6: a schema that cannot be read answers :ok and raises nothing" do
    assert :ok = ModuleReminderSweep.run("no_such_schema", @now)

    assert :ok =
             ModuleReminderSweep.run("no_such_schema", @now,
               reminder_function: fn _module_id -> raise "boom" end
             )
  end
end

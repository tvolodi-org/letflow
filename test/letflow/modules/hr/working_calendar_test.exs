defmodule Letflow.Modules.Hr.WorkingCalendarTest do
  @moduledoc """
  T-4776 (HR slice 9, H9-1; design `docs/bp/hr/h9-working-calendar.md` sections 4 and 5): the
  working calendar of a year -- the company's own rows over the country default of the country
  pack.

  Invented days only (D-261). The country rows the tests read are the KZ rows of 2026 of the pack
  (`priv/country_pack/KZ/working_calendar_2026.json`), the platform's own table.
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.TenantGrants
  alias Letflow.Audit.Entry
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Records
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Hr.WorkingCalendar
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  # The role that carries the HR permission in these tenants (T-4555): a plain tenant role, so
  # the grant is the normal per-role overlay and not an administrator's catch-all.
  @officer_role :TASK_WORKER

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4776-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4776-b")

    on_exit(fn ->
      for t <- [a, b] do
        Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(x in SolutionPackArtefactBase, where: x.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^t.tenant_id))
      end
    end)

    officers =
      for t <- [a, b] do
        {:ok, _} = EventTypes.seed!(t.schema_name)
        assert install(t.tenant_id, "org").status == 201
        assert install(t.tenant_id, "hr").status == 201
        officer = user!(t.schema_name)

        {:ok, _} =
          TenantGrants.put_role(t.schema_name, @officer_role, ["HrAccess"], %{user_id: officer.id})

        {officer.id, officer.display_name}
      end

    [
      a: a,
      b: b,
      o: elem(hd(officers), 0),
      o_name: elem(hd(officers), 1),
      ob: elem(List.last(officers), 0),
      other: user!(a.schema_name).id
    ]
  end

  describe "the effective rows of a year" do
    test "the country rows are the calendar while the company has not opened the year", %{a: a} do
      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2026"})

      assert page["source"] == "country"
      assert page["year"] == 2026
      assert length(page["items"]) == 20
      assert Enum.all?(page["items"], &(&1["source"] == "country" and is_nil(&1["id"])))

      kinds = Enum.map(page["items"], & &1["kind"]) |> Enum.uniq() |> Enum.sort()
      assert kinds == ["day_off_moved", "public_holiday"]
    end

    test "the page carries the day of the tenant (the server's date in its zone)", %{a: a} do
      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2026"})

      assert {:ok, date} = Date.from_iso8601(page["today"])
      assert Date.diff(date, Date.utc_today()) in [-1, 0, 1]
    end

    test "the company's own rows win over the country rows after the take-over", %{a: a, o: o} do
      assert {:ok, taken} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert taken["source"] == "country"
      assert taken["days"] == 20

      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2026"})
      assert page["source"] == "company"
      assert length(page["items"]) == 20
      assert Enum.all?(page["items"], &(&1["source"] == "company" and is_binary(&1["id"])))
    end

    test "the take-over of the same year twice is refused and writes nothing", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert {:error, :calendar_year_taken} = WorkingCalendar.take_over(a.schema_name, 2026, %{})

      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2026"})
      assert length(page["items"]) == 20
    end

    test "2027 has a country default, so the take-over copies it", %{a: a, o: o} do
      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2027"})
      assert length(page["items"]) == 19

      assert {:ok, taken} = WorkingCalendar.take_over(a.schema_name, "2027", %{actor_id: o})
      assert taken["source"] == "country"
      assert taken["days"] == 19
    end

    test "a year the country has no default for is opened as the company's own", %{a: a, o: o} do
      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2028"})
      assert page["items"] == []
      assert page["source"] == "country"

      assert {:ok, taken} = WorkingCalendar.take_over(a.schema_name, "2028", %{actor_id: o})
      assert taken["source"] == "manual"
      assert taken["days"] == 0

      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2028"})
      assert page["source"] == "company"
    end
  end

  describe "the write of a day" do
    test "a day cannot be typed into a year the company has not opened", %{a: a, o: o} do
      assert {:error, :calendar_year_not_taken} =
               WorkingCalendar.create(a.schema_name, day("2028-03-09"), %{actor_id: o})

      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2028"})
      assert page["items"] == []
    end

    test "the four kinds are the ones of the platform and nothing else", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})

      kinds = ~w(public_holiday day_off_moved worked_instead short_day)
      dates = ~w(2026-12-21 2026-12-22 2026-12-23 2026-12-24)

      for {kind, date} <- Enum.zip(kinds, dates) do
        assert {:ok, day} =
                 WorkingCalendar.create(
                   a.schema_name,
                   %{"date" => date, "kind" => kind, "name" => "X"},
                   %{actor_id: o}
                 )

        assert day["kind"] == kind
      end

      assert {:error, :calendar_kind_unknown} =
               WorkingCalendar.create(
                 a.schema_name,
                 %{"date" => "2026-12-30", "kind" => "weekend", "name" => "X"},
                 %{actor_id: o}
               )
    end

    test "the name is refused when it is empty or too long", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})

      assert {:error, :calendar_name_required} =
               WorkingCalendar.create(
                 a.schema_name,
                 %{"date" => "2026-12-01", "kind" => "short_day", "name" => "  "},
                 %{actor_id: o}
               )

      assert {:error, :calendar_name_too_long} =
               WorkingCalendar.create(
                 a.schema_name,
                 %{
                   "date" => "2026-12-01",
                   "kind" => "short_day",
                   "name" => String.duplicate("x", 201)
                 },
                 %{actor_id: o}
               )
    end

    test "a date carries one row", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})

      assert {:ok, _} =
               WorkingCalendar.create(
                 a.schema_name,
                 %{"date" => "2026-12-01", "kind" => "short_day", "name" => "A"},
                 %{actor_id: o}
               )

      assert {:error, :calendar_day_exists} =
               WorkingCalendar.create(
                 a.schema_name,
                 %{"date" => "2026-12-01", "kind" => "short_day", "name" => "B"},
                 %{actor_id: o}
               )
    end

    test "a swap writes two linked rows and a substitute day off stands alone", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})

      assert {:ok, one} =
               WorkingCalendar.create(
                 a.schema_name,
                 day("2026-12-04"),
                 %{actor_id: o}
               )

      assert {:ok, swap} =
               WorkingCalendar.create(
                 a.schema_name,
                 %{"date" => "2026-12-07", "kind" => "day_off_moved", "name" => "Swap"},
                 %{actor_id: o}
               )

      assert swap["kind"] == "day_off_moved"
      assert is_nil(swap["pair_id"])
      assert one["state"] == "active"
    end

    test "the second date of a swap must differ and its kind must be the partner", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})

      assert {:error, :calendar_transfer_same_date} =
               WorkingCalendar.create(
                 a.schema_name,
                 %{
                   "date" => "2026-12-07",
                   "kind" => "day_off_moved",
                   "name" => "Swap",
                   "second_date" => "2026-12-07"
                 },
                 %{actor_id: o}
               )

      assert {:error, :calendar_kind_unknown} =
               WorkingCalendar.create(
                 a.schema_name,
                 %{
                   "date" => "2026-12-07",
                   "kind" => "public_holiday",
                   "name" => "Swap",
                   "second_date" => "2026-12-12"
                 },
                 %{actor_id: o}
               )

      assert {:error, :calendar_transfer_dates_required} =
               WorkingCalendar.create(
                 a.schema_name,
                 %{
                   "date" => "2026-12-07",
                   "kind" => "day_off_moved",
                   "name" => "S",
                   "second_kind" => "worked_instead"
                 },
                 %{actor_id: o}
               )
    end

    test "a swap writes two rows that carry each other", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})

      assert {:ok, one} =
               WorkingCalendar.create(
                 a.schema_name,
                 %{
                   "date" => "2026-12-07",
                   "kind" => "day_off_moved",
                   "name" => "Swap",
                   "second_date" => "2026-12-12"
                 },
                 %{actor_id: o}
               )

      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2026"})
      swapped = Enum.filter(page["items"], &(&1["name"] == "Swap"))
      assert length(swapped) == 2
      assert Enum.all?(swapped, &(&1["pair_id"] == one["id"] or &1["id"] == one["id"]))
    end
  end

  describe "the name of the person who changed a day" do
    test "the list and the read name the actor of the day", %{a: a, o: o, o_name: o_name} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert {:ok, day} = WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      # the screen names the person and never the raw id
      assert day["changed_by"] == o
      assert day["changed_by_name"] == o_name

      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2026"})
      row = Enum.find(page["items"], &(&1["id"] == day["id"]))
      assert row["changed_by_name"] == o_name

      assert {:ok, one} = WorkingCalendar.read(a.schema_name, day["id"])
      assert one["changed_by_name"] == o_name
    end

    test "a day whose actor is unknown carries no name", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})

      # an actor that is no user of this tenant (a deleted person, a platform sentinel): the
      # reader finds no label and the day carries none
      assert {:ok, day} =
               WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{
                 actor_id: Ecto.UUID.generate()
               })

      refute Map.has_key?(day, "changed_by_name")

      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2026"})
      row = Enum.find(page["items"], &(&1["id"] == day["id"]))
      refute Map.has_key?(row, "changed_by_name")

      assert {:ok, one} = WorkingCalendar.read(a.schema_name, day["id"])
      refute Map.has_key?(one, "changed_by_name")
    end
  end

  describe "the correction, the cancel and the delete" do
    test "a rename, a kind change and a date change are the corrections of a day", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert {:ok, day} = WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      assert {:ok, renamed} =
               WorkingCalendar.update(a.schema_name, day["id"], %{"name" => "After"}, %{
                 actor_id: o
               })

      assert renamed["name"] == "After"
      assert renamed["id"] == day["id"]

      assert {:ok, kinded} =
               WorkingCalendar.update(a.schema_name, day["id"], %{"kind" => "short_day"}, %{
                 actor_id: o
               })

      assert kinded["kind"] == "short_day"

      assert {:ok, moved} =
               WorkingCalendar.update(a.schema_name, day["id"], %{"date" => "2026-12-02"}, %{
                 actor_id: o
               })

      assert moved["date"] == "2026-12-02"

      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2026"})
      row = Enum.find(page["items"], &(&1["id"] == day["id"]))
      assert row["name"] == "After"
      assert row["kind"] == "short_day"
      assert row["date"] == "2026-12-02"
    end

    # The form of the screen (web/src/modules/hr/HrCalendarDayForm.tsx) sends the date, the kind
    # and the name on every save, also when only the name was typed: the date the day already has
    # is no clash with the day itself (lib/letflow/modules/hr/working_calendar.ex).
    test "a correction that carries the day's own date is not refused as a taken date", %{
      a: a,
      o: o
    } do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert {:ok, day} = WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})
      {one, partner} = swap!(a.schema_name, "2026-12-07", "2026-12-12", o)

      for {id, date} <- [
            {day["id"], "2026-12-01"},
            {one["id"], "2026-12-07"},
            {partner, "2026-12-12"}
          ] do
        assert {:ok, renamed} =
                 WorkingCalendar.update(
                   a.schema_name,
                   id,
                   %{"date" => date, "name" => "Corrected"},
                   %{actor_id: o}
                 )

        assert renamed["name"] == "Corrected"
        assert renamed["date"] == date
      end

      # a date another row holds is still refused
      assert {:error, :calendar_day_exists} =
               WorkingCalendar.update(a.schema_name, day["id"], %{"date" => "2026-12-07"}, %{
                 actor_id: o
               })
    end

    test "a refused correction leaves the row unchanged and writes no change-log line", %{
      a: a,
      o: o
    } do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert {:ok, day} = WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      # a day without a partner refuses a second date -- the date it already got is rolled back
      assert {:error, :calendar_transfer_dates_required} =
               WorkingCalendar.update(
                 a.schema_name,
                 day["id"],
                 %{"date" => "2026-12-02", "second_date" => "2026-12-06"},
                 %{actor_id: o}
               )

      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2026"})
      row = Enum.find(page["items"], &(&1["id"] == day["id"]))
      assert row["date"] == "2026-12-01"

      refute Enum.any?(audit_entries(a.schema_name), &(&1.action == "hr_calendar_day.changed"))
    end

    test "a date of another year is refused on the create and on the correction", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2028", %{actor_id: o})

      # a swap whose second date belongs to another year would store the day under the year row
      # of another year, where the readers of that year would not find it
      assert {:error, {:field_invalid, "second_date"}} =
               WorkingCalendar.create(
                 a.schema_name,
                 %{
                   "date" => "2026-12-31",
                   "kind" => "day_off_moved",
                   "name" => "Transfer",
                   "second_date" => "2028-01-03"
                 },
                 %{actor_id: o}
               )

      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2028"})
      assert page["items"] == []

      assert {:ok, day} = WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      assert {:error, {:field_invalid, "date"}} =
               WorkingCalendar.update(a.schema_name, day["id"], %{"date" => "2028-01-04"}, %{
                 actor_id: o
               })

      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2026"})
      row = Enum.find(page["items"], &(&1["id"] == day["id"]))
      assert row["date"] == "2026-12-01"
    end

    test "a malformed date and an unknown key are refused", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})

      assert {:error, {:field_invalid, "date"}} =
               WorkingCalendar.create(
                 a.schema_name,
                 %{"date" => "2026-13-45", "kind" => "short_day", "name" => "X"},
                 %{actor_id: o}
               )

      assert {:error, {:field_not_allowed, "colour"}} =
               WorkingCalendar.create(
                 a.schema_name,
                 %{
                   "date" => "2026-12-01",
                   "kind" => "short_day",
                   "name" => "X",
                   "colour" => "red"
                 },
                 %{actor_id: o}
               )

      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2026"})
      assert length(page["items"]) == 20
    end

    test "every write of a day writes the change-log line", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert {:ok, day} = WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      entries = audit_entries(a.schema_name)

      assert Enum.any?(
               entries,
               &(&1.action == "hr_calendar_day.created" and &1.resource_id == day["id"])
             )

      assert Enum.any?(
               entries,
               &(&1.action == "hr_calendar_year.taken_over" and
                   &1.resource_type == "hr_calendar_year")
             )

      assert {:ok, _} =
               WorkingCalendar.update(a.schema_name, day["id"], %{"name" => "After"}, %{
                 actor_id: o
               })

      assert {:ok, _} = WorkingCalendar.cancel(a.schema_name, day["id"], %{actor_id: o})

      entries = audit_entries(a.schema_name)
      actions = Enum.map(entries, & &1.action)

      assert "hr_calendar_day.created" in actions
      assert "hr_calendar_day.changed" in actions
      assert "hr_calendar_day.cancelled" in actions

      assert Enum.all?(
               Enum.filter(entries, &(&1.action == "hr_calendar_day.cancelled")),
               &(&1.resource_id == day["id"])
             )
    end

    test "the cancel keeps the row and a cancelled row is not edited", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert {:ok, day} = WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      assert {:ok, cancelled} = WorkingCalendar.cancel(a.schema_name, day["id"], %{actor_id: o})
      assert cancelled["state"] == "cancelled"

      assert {:error, :calendar_day_cancelled} =
               WorkingCalendar.update(a.schema_name, day["id"], %{"name" => "B"}, %{actor_id: o})

      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2026"})
      cancelled_day = Enum.find(page["items"], &(&1["id"] == day["id"]))
      assert cancelled_day["state"] == "cancelled"
    end

    test "the delete removes the row and the day returns to the plain weekday rule", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert {:ok, day} = WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      assert {:ok, :deleted} = WorkingCalendar.delete(a.schema_name, day["id"], %{actor_id: o})
      assert {:error, :not_found} = WorkingCalendar.read(a.schema_name, day["id"])
    end

    test "the delete is refused for a year with a closed timesheet month", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert {:ok, day} = WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})
      closed_month!(a.schema_name, 2026, 12)

      assert {:error, :calendar_day_in_use} =
               WorkingCalendar.delete(a.schema_name, day["id"], %{actor_id: o})

      # the cancel stays available and keeps the row
      assert {:ok, cancelled} = WorkingCalendar.cancel(a.schema_name, day["id"], %{actor_id: o})
      assert cancelled["state"] == "cancelled"
    end

    test "the delete of one half of a swap removes both halves", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      {one, partner} = swap!(a.schema_name, "2026-12-07", "2026-12-12", o)

      assert {:ok, :deleted} = WorkingCalendar.delete(a.schema_name, one["id"], %{actor_id: o})

      assert {:error, :not_found} = WorkingCalendar.read(a.schema_name, one["id"])
      assert {:error, :not_found} = WorkingCalendar.read(a.schema_name, partner)
    end

    test "the cancel of one half of a swap cancels the other half with it", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      {one, partner} = swap!(a.schema_name, "2026-12-07", "2026-12-12", o)

      assert {:ok, cancelled} = WorkingCalendar.cancel(a.schema_name, one["id"], %{actor_id: o})
      assert cancelled["state"] == "cancelled"

      assert {:ok, other} = WorkingCalendar.read(a.schema_name, partner)
      assert other["state"] == "cancelled"
    end

    test "the correction of a swap moves the other half with it", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      {one, partner} = swap!(a.schema_name, "2026-12-07", "2026-12-12", o)

      assert {:ok, _} =
               WorkingCalendar.update(
                 a.schema_name,
                 one["id"],
                 %{"second_date" => "2026-12-13"},
                 %{
                   actor_id: o
                 }
               )

      assert {:ok, moved} = WorkingCalendar.read(a.schema_name, partner)
      assert moved["date"] == "2026-12-13"

      # the half that was corrected keeps its own date
      assert {:ok, kept} = WorkingCalendar.read(a.schema_name, one["id"])
      assert kept["date"] == "2026-12-07"

      # the change log carries a line for the half that moved with it (D7)
      assert Enum.any?(
               audit_entries(a.schema_name),
               &(&1.action == "hr_calendar_day.changed" and &1.resource_id == partner)
             )
    end

    test "the correction of a swap refuses the date the other half already has", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      {one, partner} = swap!(a.schema_name, "2026-12-07", "2026-12-12", o)

      # the two dates of a swap must differ: the correction answers the code of the create
      assert {:error, :calendar_transfer_same_date} =
               WorkingCalendar.update(
                 a.schema_name,
                 one["id"],
                 %{"second_date" => "2026-12-12"},
                 %{
                   actor_id: o
                 }
               )

      assert {:ok, other} = WorkingCalendar.read(a.schema_name, partner)
      assert other["date"] == "2026-12-12"
    end

    test "a malformed second date is refused with the field the body carries", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})

      assert {:error, {:field_invalid, "second_date"}} =
               WorkingCalendar.create(
                 a.schema_name,
                 %{
                   "date" => "2026-12-07",
                   "kind" => "day_off_moved",
                   "name" => "Swap",
                   "second_date" => "2026-13-45"
                 },
                 %{actor_id: o}
               )

      assert {:ok, day} = WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      assert {:error, {:field_invalid, "second_date"}} =
               WorkingCalendar.update(
                 a.schema_name,
                 day["id"],
                 %{"second_date" => "2026-13-45"},
                 %{
                   actor_id: o
                 }
               )
    end
  end

  describe "the rows-aware readers" do
    test "the tenant's rows decide the working days", %{a: a} do
      rows = WorkingCalendar.effective_rows(a.schema_name, 2026)

      # 2026-01-01 is a public holiday of the KZ default, 2026-01-03 a Saturday
      assert WorkingCalendar.working_day?(rows, ~D[2026-01-01]) == false
      assert WorkingCalendar.working_day?(rows, ~D[2026-01-03]) == false
      assert WorkingCalendar.working_day?(rows, ~D[2026-01-05]) == true

      # 22 weekdays of January 2026, three of them a public holiday of the KZ default
      assert WorkingCalendar.working_days_in_month(rows, 2026, 1) == 19
    end

    test "a company row wins over the country row", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert {:ok, _} = WorkingCalendar.create(a.schema_name, day("2026-01-05"), %{actor_id: o})

      rows = WorkingCalendar.effective_rows(a.schema_name, 2026)
      assert WorkingCalendar.working_day?(rows, ~D[2026-01-05]) == false
    end

    test "the leave days exclude the public holidays only", %{a: a} do
      rows = WorkingCalendar.effective_rows(a.schema_name, 2026)
      by_year = %{2026 => rows}

      # the three days of the span carry two public holidays of the KZ default (1 and 2 January)
      assert {:ok, %{days: 1, excluded: excluded, setting: "excluded"}} =
               WorkingCalendar.leave_days(by_year, ~D[2026-01-01], ~D[2026-01-03], "excluded")

      assert [%{date: ~D[2026-01-01]}, %{date: ~D[2026-01-02]}] = excluded

      assert {:ok, %{days: 3, excluded: []}} =
               WorkingCalendar.leave_days(by_year, ~D[2026-01-01], ~D[2026-01-03], "counted")

      assert {:error, :calendar_missing} =
               WorkingCalendar.leave_days(%{}, ~D[2027-01-01], ~D[2027-01-02], "excluded")

      assert {:error, :bad_span} =
               WorkingCalendar.leave_days(by_year, ~D[2026-01-03], ~D[2026-01-01], "excluded")
    end
  end

  describe "the routes of the calendar" do
    test "the list, the day and the writes answer through the module router", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert {:ok, day} = WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      list = hr_call(a, :get, "/working-calendar?year=2026", o)
      assert list.status == 200
      assert %{"items" => items, "source" => "company"} = body_of(list)
      assert length(items) == 21

      one = hr_call(a, :get, "/working-calendar/#{day["id"]}", o)
      assert one.status == 200
      assert body_of(one)["date"] == "2026-12-01"

      created =
        hr_call(a, :post, "/working-calendar", o, %{
          "date" => "2026-12-02",
          "kind" => "short_day",
          "name" => "Short"
        })

      assert created.status == 201, created.resp_body

      refused =
        hr_call(a, :post, "/working-calendar", o, %{
          "date" => "2026-12-02",
          "kind" => "short_day",
          "name" => "Short"
        })

      assert refused.status == 422
      assert body_of(refused)["reason"] == "calendar_day_exists"

      cancelled = hr_call(a, :post, "/working-calendar/#{day["id"]}/cancel", o)
      assert cancelled.status == 200
      assert body_of(cancelled)["state"] == "cancelled"

      deleted = hr_call(a, :delete, "/working-calendar/#{day["id"]}", o)
      assert deleted.status == 204
    end

    test "the correction and the refusals of the fields of the day answer through the router", %{
      a: a,
      o: o
    } do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert {:ok, day} = WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      corrected = hr_call(a, :patch, "/working-calendar/#{day["id"]}", o, %{"name" => "After"})
      assert corrected.status == 200, corrected.resp_body
      assert body_of(corrected)["name"] == "After"

      malformed =
        hr_call(a, :post, "/working-calendar", o, %{
          "date" => "2026-13-45",
          "kind" => "short_day",
          "name" => "Short"
        })

      assert malformed.status == 422
      assert body_of(malformed)["reason"] == "field_invalid"

      unknown_key =
        hr_call(a, :post, "/working-calendar", o, %{
          "date" => "2026-12-01",
          "kind" => "short_day",
          "name" => "Short",
          "colour" => "red"
        })

      assert unknown_key.status == 422
      assert body_of(unknown_key)["reason"] == "field_not_allowed"
    end

    test "a day of another tenant is not reachable", %{a: a, b: b, o: o, ob: ob} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert {:ok, day} = WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      foreign = hr_call(b, :get, "/working-calendar/#{day["id"]}", ob)
      unknown = hr_call(b, :get, "/working-calendar/#{Ecto.UUID.generate()}", ob)
      assert foreign.status == 404
      assert unknown.status == 404
      assert foreign.resp_body == unknown.resp_body

      # the day of the other tenant is not reachable from this one either
      assert {:error, :not_found} = WorkingCalendar.read(b.schema_name, day["id"])
      assert ob != o
    end

    test "a caller without the HR permission is refused on every route", %{
      a: a,
      o: o,
      other: other
    } do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert {:ok, day} = WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      for {method, path} <- [
            {:get, "/working-calendar?year=2026"},
            {:get, "/working-calendar/#{day["id"]}"},
            {:post, "/working-calendar"},
            {:post, "/working-calendar/2026/take-over"},
            {:patch, "/working-calendar/#{day["id"]}"},
            {:post, "/working-calendar/#{day["id"]}/cancel"},
            {:delete, "/working-calendar/#{day["id"]}"}
          ] do
        # a role that carries no grant at all (the grant of this tenant is on the officer role)
        conn = hr_call_as(a, method, path, other, :STOREKEEPER)
        assert conn.status == 403, "#{method} #{path} -> #{conn.status}"
      end
    end
  end

  # T-5312 (REQ-956, build row H9-5): the change log of a day of the calendar, read by the officer
  # who keeps the calendar. The lines are the tenant's own audit chain; the day is read FIRST, so
  # an id that is not a day of this tenant answers the plain 404 (INV-5).
  describe "the change log of a day" do
    test "the log of a day carries its three lines, newest first", %{a: a, o: o, o_name: o_name} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})

      assert {:ok, created} =
               WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      assert {:ok, _} =
               WorkingCalendar.update(
                 a.schema_name,
                 created["id"],
                 %{"name" => "Corrected"},
                 %{actor_id: o}
               )

      assert {:ok, _} = WorkingCalendar.cancel(a.schema_name, created["id"], %{actor_id: o})

      assert {:ok, page} = WorkingCalendar.history(a.schema_name, created["id"])

      assert page["truncated"] == false

      assert [cancelled, changed, made] = page["items"]
      assert cancelled["action"] == "hr_calendar_day.cancelled"
      assert changed["action"] == "hr_calendar_day.changed"
      assert made["action"] == "hr_calendar_day.created"

      # the moment of the write is on every line, and the lines are the newest first
      for line <- page["items"], do: assert(is_binary(line["timestamp"]))

      assert DateTime.from_iso8601(cancelled["timestamp"]) >=
               DateTime.from_iso8601(changed["timestamp"])

      assert DateTime.from_iso8601(changed["timestamp"]) >=
               DateTime.from_iso8601(made["timestamp"])

      # the readable name of the actor, never a raw id
      for line <- page["items"], do: assert(line["actor_name"] == o_name)

      # the old and the new values of the day: the date, the kind and the state
      assert made["before_state"] == nil

      assert made["after_state"] == %{
               "date" => "2026-12-01",
               "kind" => "public_holiday",
               "state" => "active"
             }

      # a correction of the NAME alone writes a line whose old and new date, kind and state are the
      # same (the chain carries no name -- the open point 1 of the entry)
      assert changed["before_state"] == changed["after_state"]

      assert changed["after_state"] == %{
               "date" => "2026-12-01",
               "kind" => "public_holiday",
               "state" => "active"
             }

      assert cancelled["before_state"] == %{
               "date" => "2026-12-01",
               "kind" => "public_holiday",
               "state" => "active"
             }

      assert cancelled["after_state"] == %{
               "date" => "2026-12-01",
               "kind" => "public_holiday",
               "state" => "cancelled"
             }
    end

    test "the log of a day of another company is not reachable and reads no line", %{
      a: a,
      b: b,
      o: o,
      ob: ob
    } do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})

      assert {:ok, created} =
               WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      # the officer of the other company names the id of a day of this one: the plain 404
      conn = hr_call(b, :get, "/working-calendar/#{created["id"]}/history", ob)
      assert conn.status == 404

      assert {:error, :not_found} = WorkingCalendar.history(b.schema_name, created["id"])

      # no line of any company is read: the chain of the other company holds none of this day
      refute Enum.any?(audit_entries(b.schema_name), &(&1.resource_id == created["id"]))
    end

    test "the log of a day of a taken-over year is empty", %{a: a, o: o} do
      assert {:ok, taken} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})
      assert taken["days"] == 20

      # the take-over writes ONE line on the YEAR, none on the days it brings
      assert {:ok, page} = WorkingCalendar.list(a.schema_name, %{"year" => "2026"})
      [first | _] = page["items"]

      assert {:ok, log} = WorkingCalendar.history(a.schema_name, first["id"])
      assert log == %{"items" => [], "truncated" => false}
    end

    test "a caller without HrAccess is refused 403 and reads no line", %{a: a, o: o, other: other} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})

      assert {:ok, created} =
               WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      conn =
        hr_call_as(a, :get, "/working-calendar/#{created["id"]}/history", other, :STOREKEEPER)

      assert conn.status == 403
    end

    test "an unknown id and a deleted day answer the same 404, so the id is no oracle", %{
      a: a,
      o: o
    } do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})

      assert {:ok, created} =
               WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      unknown = hr_call(a, :get, "/working-calendar/#{Ecto.UUID.generate()}/history", o)
      assert unknown.status == 404

      assert {:ok, _} = WorkingCalendar.delete(a.schema_name, created["id"], %{actor_id: o})

      deleted = hr_call(a, :get, "/working-calendar/#{created["id"]}/history", o)
      assert deleted.status == 404
      assert deleted.resp_body == unknown.resp_body

      # the line of the delete stays in the chain alone: the row is gone
      assert Enum.any?(audit_entries(a.schema_name), &(&1.action == "hr_calendar_day.deleted"))
    end

    test "no credential answers 401", %{a: a, o: o} do
      assert {:ok, _} = WorkingCalendar.take_over(a.schema_name, "2026", %{actor_id: o})

      assert {:ok, created} =
               WorkingCalendar.create(a.schema_name, day("2026-12-01"), %{actor_id: o})

      anonymous =
        conn(:get, "/api/v1/modules/hr/working-calendar/#{created["id"]}/history")
        |> put_req_header("x-tenant-slug", a.tenant.slug)
        |> Letflow.Router.call(Letflow.Router.init([]))

      assert anonymous.status == 401
    end
  end

  # -- helpers -----------------------------------------------------------------------------------

  defp day(date), do: %{"date" => date, "kind" => "public_holiday", "name" => "Day"}

  # A swap of two dates (D3): the day that becomes a day off and the weekend day that is worked
  # instead. The two rows carry each other; the helper returns the day and its other half.
  defp swap!(schema, date, second_date, actor) do
    {:ok, one} =
      WorkingCalendar.create(
        schema,
        %{
          "date" => date,
          "kind" => "day_off_moved",
          "name" => "Swap",
          "second_date" => second_date
        },
        %{actor_id: actor}
      )

    {one, one["pair_id"]}
  end

  # The change log of the tenant: the lines the writes of the calendar wrote.
  defp audit_entries(schema), do: Repo.all(Entry, prefix: schema)

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4776 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4776-install-trace")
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

  # A closed timesheet month of the year: the delete of a day of that year is refused.
  defp closed_month!(schema, year, month) do
    attrs = %{
      entity_type: "hr_timesheet_month",
      field_values: %{"year" => year, "month" => month, "state" => "closed"},
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: invented month)
    {:ok, %{record: r}} = Records.create_record(attrs, schema, ManagedTypes.owner_for!(Hr))
    r.record_id
  end

  defp hr_call(t, method, path, user_id, body \\ %{}),
    do: hr_call_as(t, method, path, user_id, @officer_role, body)

  # The same call with the caller's own role: the granted role reaches the route, a role without
  # the grant does not (the tenant administrator has no HrAccess, D9).
  defp hr_call_as(t, method, path, user_id, role, body \\ %{}) do
    conn(method, path)
    |> Map.put(:body_params, body)
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: user_id,
      tenant_id: t.tenant_id,
      roles: [to_string(role)]
    })
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4776-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp body_of(conn), do: Jason.decode!(conn.resp_body)
end

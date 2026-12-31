defmodule Letflow.TimeCodesTest do
  @moduledoc """
  T-4400 (HR slice 5, B1, D-268): `Letflow.TimeCodes`, its closed kind list, the KZ default file and the
  tenant table. IDs K-1 table and defaults, K-2 put and merge, K-3 rules, K-4 reset, K-5 change log,
  K-6 read functions and snapshot, K-7 tenant isolation, K-8 country file shape.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit.Entry
  alias Letflow.Repo
  alias Letflow.SodSupport, as: S
  alias Letflow.TimeCodes
  alias Letflow.TimeCodes.Kinds
  alias Letflow.TimeCodes.Row

  defp actor, do: %{user_id: Ecto.UUID.generate(), trace_id: nil}
  defp row(t, kind), do: Enum.find(TimeCodes.table(t.schema_name), &(&1.kind == kind))

  defp audits(t),
    do: Repo.all(from(a in Entry, where: a.action == "time_code.changed"), prefix: t.schema_name)

  test "K-1 the table lists the sixteen kinds with the KZ defaults; nothing is stored" do
    t = S.tenant!()
    table = TimeCodes.table(t.schema_name)
    assert Enum.map(table, & &1.kind) == Kinds.all()
    assert length(table) == 16
    assert Repo.all(Row, prefix: t.schema_name) == []

    assert %{code: "Б", counts_as_worked: false, in_totals: true, source: :default} =
             row(t, "sick_leave")

    assert %{code: "hours", counts_as_worked: true} = row(t, "worked_day")
    assert %{code: nil, legend: nil} = row(t, "night_work")
    assert Enum.count(table, &(&1.code not in [nil, "hours"])) == 7
  end

  test "K-2 put stores only the edited row and merges it over the default" do
    t = S.tenant!()

    assert {:ok, %{code: "Z9", legend: "Test", source: :tenant}} =
             TimeCodes.put_row(
               t.schema_name,
               "downtime",
               %{"code" => "Z9", "legend" => "Test"},
               actor()
             )

    assert [%{kind: "downtime"}] = Repo.all(Row, prefix: t.schema_name)
    assert %{code: "Z9", in_totals: false} = row(t, "downtime")
    assert %{code: "Б", source: :default} = row(t, "sick_leave")
  end

  test "K-2b an equal put writes nothing and no change-log line" do
    t = S.tenant!()

    assert {:ok, %{source: :default}} =
             TimeCodes.put_row(t.schema_name, "sick_leave", %{"code" => "Б"}, actor())

    assert Repo.all(Row, prefix: t.schema_name) == []
    assert audits(t) == []
  end

  test "K-3 each rule refuses with its reason and field; the row is unchanged" do
    t = S.tenant!()
    p = t.schema_name

    assert {:error, {:time_kind_unknown, "kind"}} = TimeCodes.put_row(p, "nap", %{}, actor())
    assert {:error, {:time_kind_unknown, "kind"}} = TimeCodes.put_row(p, 5, %{}, actor())

    assert {:error, {:time_code_invalid, "code"}} =
             TimeCodes.put_row(p, "business_trip", %{"code" => "123"}, actor())

    assert {:error, {:time_code_invalid, "code"}} =
             TimeCodes.put_row(p, "downtime", %{"code" => "ABCDE"}, actor())

    assert {:error, {:time_code_invalid, "code"}} =
             TimeCodes.put_row(p, "downtime", %{"code" => "a b"}, actor())

    assert {:error, {:time_code_invalid, "code"}} =
             TimeCodes.put_row(p, "downtime", %{"code" => "a\tb"}, actor())

    assert {:error, {:time_code_invalid, "code"}} =
             TimeCodes.put_row(p, "downtime", %{"code" => "hours"}, actor())

    assert {:error, {:time_code_invalid, "code"}} =
             TimeCodes.put_row(p, "downtime", %{"code" => 7}, actor())

    assert {:error, {:time_code_taken, "code", "sick_leave"}} =
             TimeCodes.put_row(p, "downtime", %{"code" => "б"}, actor())

    assert {:error, {:time_legend_too_long, "legend"}} =
             TimeCodes.put_row(p, "downtime", %{"legend" => String.duplicate("x", 201)}, actor())

    assert {:ok, _} =
             TimeCodes.put_row(p, "downtime", %{"legend" => String.duplicate("x", 200)}, actor())

    assert {:error, {:time_code_required_for_totals, "in_totals"}} =
             TimeCodes.put_row(p, "night_work", %{"in_totals" => true}, actor())

    assert {:error, {:time_code_required_for_totals, "in_totals"}} =
             TimeCodes.put_row(p, "sick_leave", %{"code" => ""}, actor())

    assert row(t, "business_trip").code == "К"
    assert row(t, "sick_leave").code == "Б"
    assert [%{kind: "downtime"}] = Repo.all(Row, prefix: p)
  end

  test "K-3b hours is allowed on a worked kind and may repeat; a taken code is case-insensitive" do
    t = S.tenant!()
    p = t.schema_name

    assert {:ok, %{code: "hours"}} =
             TimeCodes.put_row(p, "overtime", %{"code" => "Hours"}, actor())

    assert {:ok, %{code: "ab"}} = TimeCodes.put_row(p, "night_work", %{"code" => "ab"}, actor())

    assert {:error, {:time_code_taken, "code", "night_work"}} =
             TimeCodes.put_row(p, "overtime", %{"code" => "AB"}, actor())
  end

  test "K-4 reset removes the stored row and the default reads again" do
    t = S.tenant!()
    p = t.schema_name
    {:ok, _} = TimeCodes.put_row(p, "sick_leave", %{"code" => "Q1"}, actor())
    assert row(t, "sick_leave").code == "Q1"
    assert {:ok, %{code: "Б", source: :default}} = TimeCodes.reset_row(p, "sick_leave", actor())
    assert Repo.all(Row, prefix: p) == []
    assert {:ok, %{source: :default}} = TimeCodes.reset_row(p, "sick_leave", actor())
    assert {:error, {:time_kind_unknown, "kind"}} = TimeCodes.reset_row(p, "nap", actor())
  end

  test "K-5 a change and a reset write one change-log line each, with old and new values" do
    t = S.tenant!()
    p = t.schema_name
    a = actor()
    {:ok, _} = TimeCodes.put_row(p, "sick_leave", %{"code" => "Q1"}, a)
    {:ok, _} = TimeCodes.reset_row(p, "sick_leave", a)
    entries = audits(t)
    assert length(entries) == 2
    assert Enum.all?(entries, &(&1.actor_id == a.user_id))
    put = Enum.find(entries, &(&1.after_state["code"] == "Q1"))
    assert put.before_state["code"] == "Б"
    assert put.after_state["kind"] == "sick_leave"
  end

  test "K-6 code_for, legend_for, missing and snapshot" do
    t = S.tenant!()
    p = t.schema_name
    assert TimeCodes.code_for(p, "business_trip") == "К"
    assert TimeCodes.code_for(p, "night_work") == nil

    assert [%{kind: "sick_leave", code: "Б"}] =
             TimeCodes.legend_for(p, ["sick_leave", "night_work"])

    assert TimeCodes.missing(p, ["sick_leave", "night_work", "downtime"]) == [
             "night_work",
             "downtime"
           ]

    snap = TimeCodes.snapshot(p)
    assert map_size(snap) == 16

    assert snap["sick_leave"] == %{
             "code" => "Б",
             "legend" => "Больничный (временная нетрудоспособность)",
             "counts_as_worked" => false,
             "in_totals" => true
           }

    {:ok, _} = TimeCodes.put_row(p, "sick_leave", %{"code" => "Q1"}, actor())
    assert snap["sick_leave"]["code"] == "Б"
    assert TimeCodes.snapshot(p)["sick_leave"]["code"] == "Q1"
  end

  test "K-7 another tenant's table is untouched" do
    a = S.tenant!()
    b = S.tenant!()
    {:ok, _} = TimeCodes.put_row(a.schema_name, "downtime", %{"code" => "Z9"}, actor())
    assert row(b, "downtime").code == nil
    assert Repo.all(Row, prefix: b.schema_name) == []
    assert {:ok, _} = TimeCodes.put_row(b.schema_name, "study_leave", %{"code" => "Z9"}, actor())
  end

  test "K-8 the KZ file holds exactly the system kinds; an unknown country reads KZ" do
    assert map_size(Kinds.defaults("KZ")) == 16
    assert Kinds.defaults("XX") == Kinds.defaults("KZ")
    assert Kinds.valid?("downtime") and not Kinds.valid?("nap") and not Kinds.valid?(nil)
  end

  test "T-5451 a NUL byte in a legend is refused, not a 500" do
    t = S.tenant!()

    assert {:error, {:time_code_invalid, "legend"}} =
             TimeCodes.put_row(t.schema_name, "downtime", %{"legend" => "a" <> <<0>>}, actor())

    assert Repo.all(Row, prefix: t.schema_name) == []
  end
end

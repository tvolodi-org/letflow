defmodule Letflow.NumberSequences.CancelNumberTest do
  @moduledoc """
  T-4215 / BP-PLATFORM-32: a cancelled number returns only if it is the last of its series,
  otherwise it stays used and a gap is logged.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Entities.Records
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.NumberSequences
  alias Letflow.NumberSequences.Counter
  alias Letflow.Repo
  alias Letflow.Test.SandboxAutoMode

  setup do
    SandboxAutoMode.enter_auto_mode!(Repo)
    base = Fx.committed_tenant_case!("t4215-cancel")

    on_exit(fn ->
      Fx.drop_committed_tenant!(base.tenant.tenant_id)
      SandboxAutoMode.exit_auto_mode!(Repo)
    end)

    Fx.define_type!(base.schema, "ns_order", %{append_only: false})

    {:ok, _} =
      NumberSequences.create_definition(
        %{key: "order_no", entity_type: "ns_order", prefix: "ORD", padding: 4, period: "none"},
        base.schema
      )

    %{s: base.schema}
  end

  defp create(schema) do
    {:ok, %{record: record}} =
      Records.create_record(
        %{
          entity_type: "ns_order",
          field_values: %{"label" => "x"},
          actor_id: Ecto.UUID.generate(),
          idempotency_key: Fx.unique("k")
        },
        schema
      )

    record
  end

  defp counter(s), do: Repo.one(from(c in Counter, select: c.counter), prefix: s)

  test "the last number returns, one 'returned' line, the next record takes it again", %{s: s} do
    _a = create(s)
    b = create(s)
    actor = Ecto.UUID.generate()

    assert {:ok, %{outcome: "returned", number: 2, formatted: "ORD-0002"}} =
             NumberSequences.cancel_number("ns_order", b.record_id, actor, s)

    assert counter(s) == 1

    assert [%{outcome: "returned", number: 2, record_id: id, actor_id: ^actor}] =
             NumberSequences.list_gap_log(s)

    assert id == b.record_id
    assert create(s).record_number == "ORD-0002"
  end

  test "a middle number stays used, one 'gap' line, the next record takes n+1", %{s: s} do
    a = create(s)
    _b = create(s)

    assert {:ok, %{outcome: "gap", number: 1}} =
             NumberSequences.cancel_number("ns_order", a.record_id, nil, s)

    assert counter(s) == 2

    assert [%{outcome: "gap", number: 1, formatted: "ORD-0001", actor_id: nil}] =
             NumberSequences.list_gap_log(s, record_ids: [a.record_id])

    assert create(s).record_number == "ORD-0003"
  end

  test "a second cancel is refused and writes nothing", %{s: s} do
    a = create(s)
    b = create(s)
    {:ok, _} = NumberSequences.cancel_number("ns_order", a.record_id, nil, s)

    assert {:error, :already_cancelled} =
             NumberSequences.cancel_number("ns_order", a.record_id, nil, s)

    {:ok, _} = NumberSequences.cancel_number("ns_order", b.record_id, nil, s)

    assert {:error, :already_cancelled} =
             NumberSequences.cancel_number("ns_order", b.record_id, nil, s)

    assert length(NumberSequences.list_gap_log(s)) == 2
    assert counter(s) == 1
  end

  test "two concurrent cancels of the last number: one returns it, one is refused", %{s: s} do
    a = create(s)

    results =
      1..2
      |> Enum.map(fn _ ->
        Task.async(fn -> NumberSequences.cancel_number("ns_order", a.record_id, nil, s) end)
      end)
      |> Task.await_many(30_000)

    assert Enum.count(results, &match?({:ok, %{outcome: "returned"}}, &1)) == 1
    assert Enum.count(results, &match?({:error, :already_cancelled}, &1)) == 1
    assert length(NumberSequences.list_gap_log(s)) == 1
    assert counter(s) == 0
  end

  test "a record without a number answers :unnumbered", %{s: s} do
    assert {:ok, :unnumbered} =
             NumberSequences.cancel_number("ns_order", Ecto.UUID.generate(), nil, s)
  end

  test "outside a returning transaction the guards still refuse", %{s: s} do
    a = create(s)
    b = create(s)

    # a is not the last: the cancel keeps its number and writes a gap row, so both tables hold rows
    {:ok, _} = NumberSequences.cancel_number("ns_order", a.record_id, nil, s)
    assert b.record_id

    assert {:error, %Postgrex.Error{postgres: %{code: :restrict_violation}}} =
             Repo.query(~s(UPDATE "#{s}".number_sequence_counters SET counter = counter - 1))

    assert {:error, %Postgrex.Error{postgres: %{code: :restrict_violation}}} =
             Repo.query(~s(DELETE FROM "#{s}".number_sequence_numbers))

    assert {:error, %Postgrex.Error{postgres: %{code: :restrict_violation}}} =
             Repo.query(~s(DELETE FROM "#{s}".number_sequence_gap_log))

    assert NumberSequences.number_for("ns_order", a.record_id, s) == "ORD-0001"
  end

  test "another tenant's log is empty (INV-1)", %{s: s} do
    other = Fx.committed_tenant_case!("t4215-other")
    on_exit(fn -> Fx.drop_committed_tenant!(other.tenant.tenant_id) end)
    a = create(s)
    {:ok, _} = NumberSequences.cancel_number("ns_order", a.record_id, nil, s)
    assert NumberSequences.list_gap_log(other.schema) == []
  end
end

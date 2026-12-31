defmodule Letflow.NumberSequences.CounterEditTest do
  @moduledoc """
  T-4374 (HR build slice 3, P-3, D-262 item 4): the number suffix ("NN-K") and the editing of a
  counter with an audit line (who, series, old, new, reason).

    * S1 a suffix is written after the number, for both periods; no suffix leaves the format as it was;
    * S2 a bad suffix is refused;
    * E1 the counter edit sets the last used number; the next record takes the next one;
    * E2 the edit writes one audit line with who, series, old, new and reason;
    * E3 refusals (below an issued number, bad value, blank reason, unknown series) write nothing;
    * E4 the counter guard still refuses a direct lowering outside the edit;
    * E5 the route is the HR permission's, not the administrator's.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Api.Authorization
  alias Letflow.Audit
  alias Letflow.Entities.Records
  alias Letflow.EntityWritesFixture, as: Fx
  alias Letflow.NumberSequences
  alias Letflow.NumberSequences.Counter
  alias Letflow.Repo
  alias Letflow.Test.SandboxAutoMode

  setup do
    SandboxAutoMode.enter_auto_mode!(Repo)
    base = Fx.committed_tenant_case!("t4374-edit")

    on_exit(fn ->
      Fx.drop_committed_tenant!(base.tenant.tenant_id)
      SandboxAutoMode.exit_auto_mode!(Repo)
    end)

    Fx.define_type!(base.schema, "ns_order", %{append_only: false})

    {:ok, _} =
      NumberSequences.create_definition(
        %{
          key: "personnel",
          entity_type: "ns_order",
          prefix: "LS",
          padding: 2,
          period: "none",
          suffix: "К"
        },
        base.schema
      )

    %{s: base.schema, actor: %{user_id: Ecto.UUID.generate(), trace_id: "t4374"}}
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

  defp audit_lines(s) do
    {:ok, %{items: items}} =
      Audit.list_entries(%{
        prefix: s,
        page_size: 100,
        resource_type: "number_sequence_definition"
      })

    Enum.filter(items, &(&1.action == "number_sequence_counter.edit"))
  end

  test "S1 the suffix follows the number; a series without one is unchanged", %{s: s} do
    assert create(s).record_number == "LS-01-К"

    Fx.define_type!(s, "ns_plain", %{append_only: false})

    {:ok, d} =
      NumberSequences.create_definition(
        %{key: "plain", entity_type: "ns_plain", prefix: "P", padding: 3, period: "year"},
        s
      )

    assert d.suffix == nil
    assert NumberSequences.format(d, "2026", 7) == "P-2026-007"
    assert NumberSequences.format(%{d | suffix: "NN"}, "2026", 7) == "P-2026-007-NN"
  end

  test "S2 a suffix that is too long or carries a space or a newline is refused", %{s: s} do
    Fx.define_type!(s, "ns_bad", %{append_only: false})
    base = %{key: "bad", entity_type: "ns_bad", prefix: "B", padding: 2, period: "none"}

    for bad <- ["TOOLONGSUF", "a b", "K\n", "-x"] do
      assert {:error, %Ecto.Changeset{}} =
               NumberSequences.create_definition(Map.put(base, :suffix, bad), s),
             inspect(bad)
    end
  end

  test "E1 the edit sets the last used number; the next record takes the next one", %{
    s: s,
    actor: a
  } do
    assert {:ok, %{old: 0, new: 20, key: "personnel", period: "none"}} =
             NumberSequences.set_counter("personnel", 20, "start of the company's books", a, s)

    assert create(s).record_number == "LS-21-К"
    [d] = NumberSequences.list_definitions(s)
    assert NumberSequences.current_counters([d], s) == %{d.id => 21}
  end

  test "E2 one audit line: who, series, old, new, reason", %{s: s, actor: a} do
    {:ok, _} = NumberSequences.set_counter("personnel", 20, "  carried over  ", a, s)
    assert [line] = audit_lines(s)
    assert line.actor_id == a.user_id
    assert line.before_state["series"] == "personnel"
    assert line.before_state["counter"] == 0
    assert line.after_state["counter"] == 20
    assert line.after_state["reason"] == "carried over"
  end

  test "E3 refusals write nothing", %{s: s, actor: a} do
    _ = create(s)
    _ = create(s)
    _ = create(s)

    assert {:error, :below_issued} = NumberSequences.set_counter("personnel", 2, "x", a, s)
    assert {:error, :invalid_value} = NumberSequences.set_counter("personnel", -1, "x", a, s)
    assert {:error, :invalid_value} = NumberSequences.set_counter("personnel", "7", "x", a, s)

    assert {:error, :invalid_value} =
             NumberSequences.set_counter("personnel", 10 ** 13, "x", a, s)

    assert {:error, :invalid_reason} = NumberSequences.set_counter("personnel", 9, "   ", a, s)
    assert {:error, :invalid_reason} = NumberSequences.set_counter("personnel", 9, nil, a, s)

    assert {:error, :invalid_reason} =
             NumberSequences.set_counter("personnel", 9, String.duplicate("a", 501), a, s)

    assert {:error, :not_found} = NumberSequences.set_counter("nope", 9, "x", a, s)

    assert audit_lines(s) == []
    assert Repo.one(from(c in Counter, select: c.counter), prefix: s) == 3
    # raising to exactly the highest issued number is allowed
    assert {:ok, %{old: 3, new: 3}} = NumberSequences.set_counter("personnel", 3, "same", a, s)
  end

  test "T-5451 a NUL byte in the reason is refused, not a 500", %{s: s, actor: a} do
    assert {:error, :invalid_reason} =
             NumberSequences.set_counter("personnel", 9, "a" <> <<0>>, a, s)

    assert audit_lines(s) == []
  end

  test "E4 outside the edit the counter still cannot be lowered", %{s: s, actor: a} do
    {:ok, _} = NumberSequences.set_counter("personnel", 20, "x", a, s)

    assert_raise Postgrex.Error, ~r/cannot be lowered/, fn ->
      Repo.update_all(from(c in Counter), [set: [counter: 5]], prefix: s)
    end

    assert Repo.one(from(c in Counter, select: c.counter), prefix: s) == 20
  end

  test "E5 the edit route needs the HR permission, which the administrator does not hold" do
    assert Authorization.endpoint_policy_key("PUT", "/number-sequences/:key/counter") == :HrAccess
    refute Authorization.has_permission_in_scope?([:TENANT_ADMIN], :HrAccess, false)

    assert Authorization.has_permission_in_scope?(
             [:TENANT_ADMIN],
             :HrAccess,
             false,
             %{TENANT_ADMIN: [:HrAccess]}
           )
  end
end

defmodule Letflow.Instances.AbandonedStartSweepTest do
  @moduledoc """
  T-3303 (START-6, slice P6 of `docs/design-process-start-and-forms-2026-11-28.md` §6.5): the sweep of
  ABANDONED EMPTY STARTS — owner question 1 of D-219, accepted 28 Nov 2026.

  The rule under test (the module's own moduledoc states it in full):

  * an instance is swept when it is ACTIVE, was started by a PERSON, is not a sub-process child, has NO
    completed/cancelled task row at all (nothing was ever filled), its OLDEST task row is a STARTER task
    (the first task of a menu-started process), and that row is older than the configured age;
  * a STARTED-AND-FILLED instance is never swept (the first task completed → the instance has a
    non-pending row → it never qualifies again);
  * an ordinary flow (a first task that carries a ROLE) is never swept, so a long human wait is safe;
  * the sweep calls the EXISTING `Letflow.Engine.cancel_instance/3`, as the platform (no person did it).

  Uses `Letflow.DataCase` (real Postgres, per `docs/guides/test_developer_guide.md` DIRECTIVE T-1 --
  no mocked database). Each test provisions its own tenant schema.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Audit
  alias Letflow.Definitions
  alias Letflow.Engine
  alias Letflow.Engine.Task, as: EngineTask
  alias Letflow.EventStore
  alias Letflow.EventStore.Event
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Instances.AbandonedStartSweep
  alias Letflow.TenantFixture

  # ------------------------------------------------------------------------------
  # Fixtures
  # ------------------------------------------------------------------------------

  defp provisioned_tenant do
    TenantFixture.provisioned_tenant!(
      slug_prefix: "t3303",
      display_name: "T-3303 Abandoned Start Sweep Tenant"
    )
  end

  defp unique_name(prefix \\ "t3303-def") do
    prefix <> "-" <> to_string(System.unique_integer([:positive, :monotonic]))
  end

  defp unique_idempotency_key(prefix) do
    prefix <> "-" <> to_string(System.unique_integer([:positive, :monotonic]))
  end

  # START -> HUMAN_TASK(STARTER) -> END. The shape of a menu-started process whose first task is
  # the form (D-219): the task belongs to the person who started the instance.
  defp graph_starter_task do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "task",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{"role" => "approver", "assignee_type" => "STARTER"}
        },
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "task"},
        %{"id" => "e2", "source" => "task", "target" => "end"}
      ]
    }
  end

  # START -> HUMAN_TASK(STARTER) -> HUMAN_TASK(role) -> END. After the first task is filled the
  # instance is still ACTIVE with a COMPLETED row and a PENDING row: the case where the sweep must
  # not take a started-and-filled instance.
  defp graph_starter_task_then_role_task do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{
          "id" => "task1",
          "node_type" => "HUMAN_TASK",
          "attributes" => %{"role" => "approver", "assignee_type" => "STARTER"}
        },
        %{"id" => "task2", "node_type" => "HUMAN_TASK", "attributes" => %{"role" => "approver"}},
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "task1"},
        %{"id" => "e2", "source" => "task1", "target" => "task2"},
        %{"id" => "e3", "source" => "task2", "target" => "end"}
      ]
    }
  end

  # START -> HUMAN_TASK(role) -> END. An ordinary flow: its first task carries a role, not STARTER.
  defp graph_role_task do
    %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{"id" => "task", "node_type" => "HUMAN_TASK", "attributes" => %{"role" => "approver"}},
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "task"},
        %{"id" => "e2", "source" => "task", "target" => "end"}
      ]
    }
  end

  defp active_definition!(schema_name, graph) do
    assert {:ok, definition} =
             Definitions.create(
               %{
                 name: unique_name(),
                 version: "1.0.0",
                 graph: graph,
                 created_by: Ecto.UUID.generate()
               },
               prefix: schema_name
             )

    assert {:ok, %{definition: activated}} =
             Definitions.activate(definition.id, prefix: schema_name)

    activated
  end

  # Starts an instance as a PERSON (a user id), so the projection carries `started_by` and the first
  # task carries `starter_id`.
  defp start_instance!(schema_name, graph) do
    definition = active_definition!(schema_name, graph)

    assert {:ok, created} =
             Engine.create(
               %{
                 definition_id: definition.id,
                 initial_variables: %{},
                 actor_id: Ecto.UUID.generate(),
                 idempotency_key: unique_idempotency_key("start")
               },
               prefix: schema_name
             )

    created.instance_id
  end

  defp backdate_tasks!(schema_name, instance_id, age_seconds) do
    old =
      DateTime.utc_now()
      |> DateTime.add(-age_seconds, :second)
      |> DateTime.truncate(:microsecond)

    {count, _} =
      Repo.update_all(
        from(t in EngineTask, prefix: ^schema_name, where: t.instance_id == ^instance_id),
        set: [inserted_at: old]
      )

    count
  end

  defp projection(schema_name, instance_id) do
    Repo.get!(InstanceProjection, instance_id, prefix: schema_name)
  end

  defp task_rows(schema_name, instance_id) do
    Repo.all(
      from(t in EngineTask, where: t.instance_id == ^instance_id, order_by: [asc: t.inserted_at]),
      prefix: schema_name
    )
  end

  defp cancelled_events(schema_name, instance_id) do
    Repo.all(
      from(e in Event,
        where: e.instance_id == ^instance_id and e.event_type == "INSTANCE_CANCELLED"
      ),
      prefix: schema_name
    )
  end

  defp cancel_audit_rows(schema_name, instance_id) do
    Repo.all(
      from(a in Audit.Entry,
        where:
          a.resource_id == ^instance_id and a.resource_type == "instance" and
            a.action == "instance.cancel"
      ),
      prefix: schema_name
    )
  end

  defp sweep(schema_name, opts \\ []) do
    AbandonedStartSweep.run(schema_name, Keyword.put_new(opts, :max_age_seconds, 3_600))
  end

  # ------------------------------------------------------------------------------
  # The sweep takes an abandoned empty start
  # ------------------------------------------------------------------------------

  describe "T-3303 P6: an untouched first task past the age is cancelled" do
    test "the instance is cancelled, the task with it, one event, and the audit row says \"system\"" do
      %{schema_name: schema_name} = provisioned_tenant()
      instance_id = start_instance!(schema_name, graph_starter_task())

      [task] = task_rows(schema_name, instance_id)
      assert task.assignee_type == "STARTER"
      assert task.starter_id != nil
      assert task.status == :pending

      assert 1 == backdate_tasks!(schema_name, instance_id, 2 * 86_400)

      counters = sweep(schema_name)

      assert counters.candidates == 1
      assert counters.cancelled == 1
      assert counters.failed == 0

      assert projection(schema_name, instance_id).status == :cancelled
      assert projection(schema_name, instance_id).cancelled_at != nil

      [cancelled_task] = task_rows(schema_name, instance_id)
      assert cancelled_task.status == :cancelled
      assert cancelled_task.cancelled_at != nil

      # The EVENT names the platform actor; the AUDIT row names NO person and says in the row
      # itself that the system did it (decision 0094 (d), C2: `actor_id: nil`, `actor_kind:
      # "system"`).
      assert [event] = cancelled_events(schema_name, instance_id)
      assert event.event_type == "INSTANCE_CANCELLED"
      assert event.actor_id == EventStore.platform_actor_id()

      assert [audit_row] = cancel_audit_rows(schema_name, instance_id)
      assert audit_row.actor_id == nil
      assert audit_row.actor_kind == "system"
    end
  end

  # ------------------------------------------------------------------------------
  # A started-and-filled instance is never swept
  # ------------------------------------------------------------------------------

  describe "T-3303 P6: a started-and-filled instance is never swept" do
    test "the first task completed and the instance is still ACTIVE: the sweep takes nothing" do
      %{schema_name: schema_name} = provisioned_tenant()
      instance_id = start_instance!(schema_name, graph_starter_task_then_role_task())

      [first_task] = task_rows(schema_name, instance_id)

      assert {:ok, _result} =
               Engine.complete_task(
                 first_task.id,
                 %{
                   output_variables: %{},
                   actor_id: Ecto.UUID.generate(),
                   idempotency_key: unique_idempotency_key("complete")
                 },
                 prefix: schema_name
               )

      # The instance is still ACTIVE: the first task is done, the second one waits.
      assert projection(schema_name, instance_id).status == :active
      assert [completed, pending] = task_rows(schema_name, instance_id)
      assert completed.status == :completed
      assert pending.status == :pending

      assert 2 == backdate_tasks!(schema_name, instance_id, 2 * 86_400)

      counters = sweep(schema_name)

      assert counters.candidates == 0
      assert counters.cancelled == 0
      assert projection(schema_name, instance_id).status == :active
      assert cancelled_events(schema_name, instance_id) == []
    end

    test "a filled instance stays unswept on every later run, not only on the first one" do
      %{schema_name: schema_name} = provisioned_tenant()
      instance_id = start_instance!(schema_name, graph_starter_task_then_role_task())

      [first_task] = task_rows(schema_name, instance_id)

      assert {:ok, _result} =
               Engine.complete_task(
                 first_task.id,
                 %{
                   output_variables: %{},
                   actor_id: Ecto.UUID.generate(),
                   idempotency_key: unique_idempotency_key("complete")
                 },
                 prefix: schema_name
               )

      assert 2 == backdate_tasks!(schema_name, instance_id, 2 * 86_400)

      assert %{cancelled: 0, candidates: 0} = sweep(schema_name)
      assert %{cancelled: 0, candidates: 0} = sweep(schema_name)

      assert projection(schema_name, instance_id).status == :active
    end
  end

  # ------------------------------------------------------------------------------
  # What is NOT swept
  # ------------------------------------------------------------------------------

  describe "T-3303 P6: what is not swept" do
    test "a first task that carries a role is never swept, however long it waits" do
      %{schema_name: schema_name} = provisioned_tenant()
      instance_id = start_instance!(schema_name, graph_role_task())

      [task] = task_rows(schema_name, instance_id)
      assert task.assignee_type == "ROLE"

      assert 1 == backdate_tasks!(schema_name, instance_id, 30 * 86_400)

      counters = sweep(schema_name)

      assert counters.candidates == 0
      assert counters.cancelled == 0
      assert projection(schema_name, instance_id).status == :active
    end

    test "a fresh first task is not swept: the age has not passed" do
      %{schema_name: schema_name} = provisioned_tenant()
      instance_id = start_instance!(schema_name, graph_starter_task())

      counters = sweep(schema_name)

      assert counters.candidates == 0
      assert counters.cancelled == 0
      assert projection(schema_name, instance_id).status == :active
    end

    test "an instance started by the system (no person) is not swept" do
      %{schema_name: schema_name} = provisioned_tenant()
      instance_id = start_instance!(schema_name, graph_starter_task())

      # A system start has no `started_by` (`Letflow.Engine.starter_of/1` returns nil for it).
      projection_row = projection(schema_name, instance_id)
      assert projection_row.started_by != nil

      projection_row
      |> Ecto.Changeset.change(started_by: nil)
      |> Repo.update!(prefix: schema_name)

      assert 1 == backdate_tasks!(schema_name, instance_id, 2 * 86_400)

      counters = sweep(schema_name)

      assert counters.candidates == 0
      assert counters.cancelled == 0
      assert projection(schema_name, instance_id).status == :active
    end

    test "a sub-process child is not swept" do
      %{schema_name: schema_name} = provisioned_tenant()
      instance_id = start_instance!(schema_name, graph_starter_task())
      # The child's own parent: a real instance of the same tenant (the FK points there).
      parent_id = start_instance!(schema_name, graph_starter_task())

      projection_row = projection(schema_name, instance_id)

      projection_row
      |> Ecto.Changeset.change(parent_instance_id: parent_id)
      |> Repo.update!(prefix: schema_name)

      assert 1 == backdate_tasks!(schema_name, instance_id, 2 * 86_400)

      counters = sweep(schema_name)

      assert counters.candidates == 0
      assert counters.cancelled == 0
      assert projection(schema_name, instance_id).status == :active
    end
  end

  # ------------------------------------------------------------------------------
  # The sweep runs once, and it goes on when one instance fails
  # ------------------------------------------------------------------------------

  describe "T-3303 P6: the sweep is bounded and isolated" do
    test "a second run over the same instance cancels nothing more" do
      %{schema_name: schema_name} = provisioned_tenant()
      instance_id = start_instance!(schema_name, graph_starter_task())

      assert 1 == backdate_tasks!(schema_name, instance_id, 2 * 86_400)

      assert %{cancelled: 1} = sweep(schema_name)
      assert %{candidates: 0, cancelled: 0} = sweep(schema_name)

      assert length(cancelled_events(schema_name, instance_id)) == 1
      assert projection(schema_name, instance_id).status == :cancelled
    end

    test "a cancel that raises is counted as failed and the sweep goes on to the next instance" do
      %{schema_name: schema_name} = provisioned_tenant()
      first_id = start_instance!(schema_name, graph_starter_task())
      second_id = start_instance!(schema_name, graph_starter_task())

      assert 1 == backdate_tasks!(schema_name, first_id, 2 * 86_400)
      assert 1 == backdate_tasks!(schema_name, second_id, 2 * 86_400)

      cancel = fn
        _id, _attrs, _opts -> raise "the cancel blew up"
      end

      counters =
        AbandonedStartSweep.run(schema_name,
          max_age_seconds: 3_600,
          cancel: cancel
        )

      assert counters.candidates == 2
      assert counters.failed == 2
      assert counters.cancelled == 0
      assert projection(schema_name, first_id).status == :active
      assert projection(schema_name, second_id).status == :active
    end

    test "an instance that is already cancelled is counted as skipped, not as cancelled" do
      %{schema_name: schema_name} = provisioned_tenant()
      instance_id = start_instance!(schema_name, graph_starter_task())

      assert 1 == backdate_tasks!(schema_name, instance_id, 2 * 86_400)

      counters =
        AbandonedStartSweep.run(schema_name,
          max_age_seconds: 3_600,
          cancel: fn _id, _attrs, _opts -> {:error, {:instance_already_terminal, :cancelled}} end
        )

      assert counters.candidates == 1
      assert counters.skipped == 1
      assert counters.cancelled == 0
    end
  end

  # ------------------------------------------------------------------------------
  # The configuration and the cadence
  # ------------------------------------------------------------------------------

  describe "T-3303 P6: the configuration" do
    test "the sweep is off by default and the age defaults to 24 hours" do
      assert Application.get_env(:letflow, :abandoned_start_sweep) == nil
      assert AbandonedStartSweep.enabled?() == false
      assert AbandonedStartSweep.max_age_seconds() == 86_400
      assert AbandonedStartSweep.interval_minutes() == 60
    end

    test "the config is read fresh, and a nonsense age falls back to the default" do
      Application.put_env(:letflow, :abandoned_start_sweep, enabled: true, max_age_seconds: 120)
      on_exit(fn -> Application.delete_env(:letflow, :abandoned_start_sweep) end)

      assert AbandonedStartSweep.enabled?() == true
      assert AbandonedStartSweep.max_age_seconds() == 120

      Application.put_env(:letflow, :abandoned_start_sweep, enabled: true, max_age_seconds: 0)
      assert AbandonedStartSweep.max_age_seconds() == 86_400
    end

    test "a sweep is due at once when it never ran, and not before its own interval elapsed" do
      assert AbandonedStartSweep.due?(nil) == true

      Application.put_env(:letflow, :abandoned_start_sweep, enabled: true, interval_minutes: 60)
      on_exit(fn -> Application.delete_env(:letflow, :abandoned_start_sweep) end)

      just_now = DateTime.utc_now()
      assert AbandonedStartSweep.due?(just_now) == false

      an_hour_ago = DateTime.add(just_now, -61 * 60, :second)
      assert AbandonedStartSweep.due?(an_hour_ago) == true
    end
  end
end

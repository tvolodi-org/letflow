defmodule Letflow.PlatformFunctions.ProblemReportIdempotentReplayTest do
  @moduledoc """
  The IDEMPOTENCY of the problem report family (T-3022, BP-PLATFORM-12 G1; the design
  record `docs/design-bp-platform-12.md` sections 4 and 10).

  Both entries are keyed by the report: the report is what the process is about, so a
  repeat of the same step is THE SAME call. The rule of the dispatcher (the S8 rule of
  the platform-call authority) is that the same key with the same arguments returns the
  FIRST result and the body does not run a second time.

  The test drives the real dispatcher with the real body and proves the rule for the
  family: the report's status is CHANGED between the two calls, and the replay still
  answers the status the FIRST call read. A body that ran again would answer the new
  status, so the test fails if the call is not idempotent.

  The path is the product's own: the catalogue entry, the closed registry, the durable
  dispatcher, the authority fence (the activator holds `:ProblemReportsManage` in the
  platform tenant) and the per-step result row.

  `async: false`: the platform tenant is application configuration, which is VM-global.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Definitions
  alias Letflow.Definitions.Activator
  alias Letflow.PlatformFunctions.Dispatcher
  alias Letflow.PlatformFunctions.Dispatcher.StepDispatch
  alias Letflow.ProblemReports.Report
  alias Letflow.Repo
  alias Letflow.Support.PlatformCallFixture, as: Fx
  alias Letflow.Support.PlatformTenantFixture, as: PlatformFx

  @function "problem_report.read"

  setup do
    tenant = Fx.tenant!("t3022-idem")
    PlatformFx.pin!(tenant.tenant_id)

    admin = Fx.user!(tenant.schema_name, "admin")
    Fx.platform_admin!(tenant.schema_name, admin)

    %{tenant: tenant, admin: admin}
  end

  test "the same report twice is ONE call, and the first result is returned", ctx do
    report = report!(ctx, %{status: "received"})
    definition = activated(ctx)

    assert {:ok, %{status: :armed, dispatch: first}} = arm(ctx, definition, report.id)

    assert {:ok, {:advanced, outputs}} =
             Dispatcher.attempt_dispatch(first.id, ctx.tenant.schema_name)

    assert outputs == %{
             "report_status" => "received",
             "report_number" => "SR-" <> Integer.to_string(report.seq)
           }

    # The owner decides the report: its status changes under the running process.
    {1, _} =
      Repo.update_all(
        from(r in Report, where: r.id == ^report.id),
        [set: [status: "answered"]],
        prefix: ctx.tenant.schema_name
      )

    # The very same call again: the FIRST result is returned and nothing runs.
    assert {:ok, %{status: :replayed, dispatch: replay, outputs: replayed}} =
             arm(ctx, definition, report.id)

    assert replay.id == first.id
    assert replayed == outputs
    assert replayed["report_status"] == "received"

    # One row, one attempt: the body ran exactly once.
    rows =
      StepDispatch
      |> where([d], d.tenant_id == ^ctx.tenant.tenant_id)
      |> Repo.all(prefix: ctx.tenant.schema_name)

    assert length(rows) == 1
    stored = Repo.get!(StepDispatch, first.id, prefix: ctx.tenant.schema_name)
    assert stored.attempt_index == 1
    assert stored.status == :advanced
  end

  test "a different report is a different call", ctx do
    first_report = report!(ctx, %{status: "received"})
    second_report = report!(ctx, %{status: "received"})
    definition = activated(ctx)

    assert {:ok, %{status: :armed, dispatch: first}} = arm(ctx, definition, first_report.id)

    assert {:ok, {:advanced, _outputs}} =
             Dispatcher.attempt_dispatch(first.id, ctx.tenant.schema_name)

    # The key is the report, so another report is another call, not a key reuse.
    assert {:ok, %{status: :armed, dispatch: second}} = arm(ctx, definition, second_report.id)
    assert second.id != first.id

    assert {:ok, {:advanced, outputs}} =
             Dispatcher.attempt_dispatch(second.id, ctx.tenant.schema_name)

    assert outputs["report_number"] == "SR-" <> Integer.to_string(second_report.seq)
  end

  defp arm(ctx, definition, report_id) do
    Dispatcher.arm(
      prefix: ctx.tenant.schema_name,
      instance_id: Ecto.UUID.generate(),
      definition_id: definition.id,
      node_id: "call",
      function: @function,
      inputs: %{"report_id" => report_id}
    )
  end

  # The definition that calls the family, activated by a platform administrator (who
  # holds `:ProblemReportsManage`, the atom of the owner inbox).
  defp activated(ctx) do
    call = Fx.call(@function, %{"report_id" => %{"var" => "report_id"}})
    draft = Fx.definition!(ctx.tenant.schema_name, Fx.graph(call), "t3022-idem")

    activator =
      Activator.from_auth_context(%{user_id: ctx.admin.id, roles: ["PLATFORM_ADMIN"]}, true)

    assert {:ok, %{already_active: false}} =
             Definitions.activate(draft.id,
               prefix: ctx.tenant.schema_name,
               activator: activator
             )

    Repo.get!(Definitions.ProcessDefinition, draft.id, prefix: ctx.tenant.schema_name)
  end

  # A report of a company, in the platform tenant's schema.
  defp report!(ctx, attrs) do
    %Report{}
    |> Ecto.Changeset.change(
      Map.merge(
        %{
          tenant_id: ctx.tenant.tenant_id,
          reporter_tenant_id: ctx.tenant.tenant_id,
          reporter_user_id: Ecto.UUID.generate(),
          reporter_name: "Reporter",
          text: "The purchase date is not retained after commissioning",
          context: %{},
          consented_at: DateTime.utc_now(),
          class: "problem",
          status: "received"
        },
        attrs
      )
    )
    |> Repo.insert!(prefix: ctx.tenant.schema_name)
  end
end

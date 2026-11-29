defmodule Letflow.PlatformFunctions.Impl.ProblemReportRequireClosedTest do
  @moduledoc """
  The body of `problem_report.require_closed` (T-3022, BP-PLATFORM-12 G1; the design
  record `docs/design-bp-platform-12.md` sections 2, 4, 5 and 10).

  The closing check of the "handle a problem report" process: it passes when the report
  is closed and is refused with `platform_call_report_not_closed` while the report is
  still open. The step is retryable by design (the owner decides the report through the
  inbox route and the failed step is retried).

  The CLOSED SET is not written here: the test derives it from the product's own
  transition table (`Letflow.ProblemReports.Inbox.transition/2`, which refuses a
  transition from a closed status with `:report_closed`), so the check and the inbox
  cannot drift apart.

  The other three codes are the read entry's own, because both read the SAME report
  through the same read.

  `async: false`: the platform tenant is application configuration, which is VM-global.
  """

  use Letflow.DataCase, async: false

  alias Letflow.PlatformFunctions.Impl.ProblemReportRequireClosed
  alias Letflow.ProblemReports.{Inbox, Report}
  alias Letflow.Repo
  alias Letflow.Support.PlatformTenantFixture, as: PlatformFx
  alias Letflow.TenantFixture

  # Every status the table of `problem_reports` allows for a report of a company
  # (the CHECK constraint of the migration `20261115100001_add_owner_review_items`).
  @statuses ~w(received in_work answered fixed not_done)

  setup do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: "t3022-closed")
    PlatformFx.pin!(tenant.tenant_id)

    %{tenant: tenant}
  end

  describe "the closed check" do
    test "it passes exactly for the statuses the inbox itself calls closed", ctx do
      for status <- @statuses do
        report = report!(ctx, %{status: status})

        result =
          ProblemReportRequireClosed.run(%{inputs: %{"report_id" => report.id}})

        if closed?(status) do
          assert {:ok, %{}} = result, "the inbox calls #{status} closed, so the check passes"
        else
          assert {:error, :platform_call_report_not_closed} = result,
                 "the inbox calls #{status} open, so the check refuses it"
        end
      end
    end

    test "an open report is refused with the not-closed code", ctx do
      report = report!(ctx, %{status: "in_work"})

      assert {:error, :platform_call_report_not_closed} =
               ProblemReportRequireClosed.run(%{inputs: %{"report_id" => report.id}})
    end

    test "a closed report passes and writes nothing", ctx do
      report = report!(ctx, %{status: "answered"})

      assert {:ok, %{}} = ProblemReportRequireClosed.run(%{inputs: %{"report_id" => report.id}})

      # The check is a READ: the report is untouched.
      stored = Repo.get!(Report, report.id, prefix: ctx.tenant.schema_name)
      assert stored.status == "answered"
      assert stored.last_action == nil
    end
  end

  describe "the other three codes" do
    test "an item of the owner's own list is refused with the class code", ctx do
      review = review!(ctx)

      assert {:error, :platform_call_report_class_invalid} =
               ProblemReportRequireClosed.run(%{inputs: %{"report_id" => review.id}})
    end

    test "an unknown, a malformed and an over-long id are refused with the SAME code" do
      for id <- [Ecto.UUID.generate(), "not-a-uuid", "", String.duplicate("a", 4096)] do
        assert {:error, :platform_call_report_not_found} =
                 ProblemReportRequireClosed.run(%{inputs: %{"report_id" => id}}),
               "#{inspect(id)} is not refused as an unknown id"
      end
    end

    test "a read that fails is refused with the read-failed code" do
      # No platform tenant is pinned: the inbox cannot resolve the schema it reads.
      PlatformFx.pin!(nil)

      assert {:error, :platform_call_report_read_failed} =
               ProblemReportRequireClosed.run(%{inputs: %{"report_id" => Ecto.UUID.generate()}})
    end

    test "the body never raises: a malformed context is a refusal" do
      assert {:error, :platform_call_arg_invalid} = ProblemReportRequireClosed.run(%{})
      assert {:error, :platform_call_arg_invalid} = ProblemReportRequireClosed.run(nil)

      assert {:error, :platform_call_arg_invalid} =
               ProblemReportRequireClosed.run(%{inputs: "no"})
    end
  end

  # True when the product's own transition table refuses a decision on the status,
  # which is what "closed" means for a report of a company.
  defp closed?(status) do
    match?({:error, :report_closed}, Inbox.transition(status, "answer"))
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

  # An item of the owner's own list (`class = 'review'`): no reporting user, an owner
  # reference and a kind of its own.
  defp review!(ctx) do
    report!(ctx, %{
      class: "review",
      status: "for_review",
      owner_ref: "O-001",
      kind: "review",
      reporter_user_id: nil,
      reporter_name: nil
    })
  end
end

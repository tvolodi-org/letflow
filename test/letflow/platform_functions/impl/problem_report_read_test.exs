defmodule Letflow.PlatformFunctions.Impl.ProblemReportReadTest do
  @moduledoc """
  The body of `problem_report.read` (T-3022, BP-PLATFORM-12 G1; the design record
  `docs/design-bp-platform-12.md` sections 4, 5 and 10).

  The body reads the report of the platform inbox through the product's OWN read
  (`Letflow.ProblemReports.Inbox.get/1`) and answers the four codes of the design
  record's section 5:

    * `platform_call_report_not_found` -- an unknown, a malformed or a purged id: ONE
      answer for all three (INV-5);
    * `platform_call_report_class_invalid` -- an item of the owner's own list is not a
      report a company sent;
    * `platform_call_report_read_failed` -- the read of the platform schema failed
      (INV-8);
    * and the success: the status and the number of the report, and NOTHING else (the
      customer's text never leaves the platform schema, INV-4).

  `async: false`: the platform tenant is application configuration, which is VM-global.
  """

  use Letflow.DataCase, async: false

  alias Letflow.PlatformFunctions.Impl.ProblemReportRead
  alias Letflow.ProblemReports.Report
  alias Letflow.Repo
  alias Letflow.Support.PlatformTenantFixture, as: PlatformFx
  alias Letflow.TenantFixture

  setup do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: "t3022-read")
    PlatformFx.pin!(tenant.tenant_id)

    %{tenant: tenant}
  end

  describe "the read of a report" do
    test "it answers the status and the number, and nothing else", ctx do
      report = report!(ctx, %{status: "received"})

      assert {:ok, outputs} = ProblemReportRead.run(%{inputs: %{"report_id" => report.id}})

      assert outputs == %{
               "report_status" => "received",
               "report_number" => "SR-" <> Integer.to_string(report.seq)
             }

      # The customer's text is not among the outputs (INV-4).
      refute Map.has_key?(outputs, "text")
      refute Map.has_key?(outputs, "reporter")
    end

    test "it reads the report of the platform schema only", ctx do
      report = report!(ctx, %{})

      # The report lives in the PLATFORM tenant's schema, and the body reads it from
      # there: the pin names the platform tenant, so the read finds the row.
      assert {:ok, _outputs} = ProblemReportRead.run(%{inputs: %{"report_id" => report.id}})
    end
  end

  describe "the four codes" do
    test "an item of the owner's own list is refused with the class code", ctx do
      review = review!(ctx)

      assert {:error, :platform_call_report_class_invalid} =
               ProblemReportRead.run(%{inputs: %{"report_id" => review.id}})
    end

    test "an unknown, a malformed and an over-long id are refused with the SAME code" do
      for id <- [Ecto.UUID.generate(), "not-a-uuid", "", String.duplicate("a", 4096)] do
        assert {:error, :platform_call_report_not_found} =
                 ProblemReportRead.run(%{inputs: %{"report_id" => id}}),
               "#{inspect(id)} is not refused as an unknown id"
      end
    end

    test "a read that fails is refused with the read-failed code" do
      # No platform tenant is pinned: the inbox cannot resolve the schema it reads.
      PlatformFx.pin!(nil)

      assert {:error, :platform_call_report_read_failed} =
               ProblemReportRead.run(%{inputs: %{"report_id" => Ecto.UUID.generate()}})
    end

    test "the body never raises: a malformed context is a refusal" do
      assert {:error, :platform_call_arg_invalid} = ProblemReportRead.run(%{})
      assert {:error, :platform_call_arg_invalid} = ProblemReportRead.run(nil)
      assert {:error, :platform_call_arg_invalid} = ProblemReportRead.run(%{inputs: "nope"})
    end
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

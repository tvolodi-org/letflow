defmodule Letflow.PlatformFunctions.ProblemReportFamilyTest do
  @moduledoc """
  The problem report family's catalogue entries (T-3022, BP-PLATFORM-12 G1; the design
  record `docs/design-bp-platform-12.md` sections 4, 5 and 10).

  The catalogue is code: an entry exists only if it is compiled into the build, and there
  is no write route and no run-time registration. This test pins what a caller of the
  read route sees and what the two entries DECLARE:

    * both entries are listed for the PLATFORM TENANT and hidden from a company tenant
      (INV-10): the catalogue is the platform's own list, and a company tenant's designer
      must not be able to probe which platform functions exist;
    * the permission is `:ProblemReportsManage`, the PLATFORM-scope atom the owner inbox
      routes already declare -- the open point D4 of the design record asked whether the
      catalogue validator accepts a permission other than `:TenantsManage`;
    * the report id is a START input, so a human task's completer may never decide what
      the platform steps read (the T-2430 rule carried over by source class);
    * both entries are READ-ONLY and keyed by the report, so a repeat of the same step is
      the same call.

  No database: the catalogue is compiled into the build. `async: true` is safe.
  """

  use ExUnit.Case, async: true

  @moduletag :unit

  alias Letflow.PlatformFunctions.Catalog
  alias Letflow.PlatformFunctions.Entry
  alias Letflow.PlatformFunctions.ProblemReportFamily

  @names ["problem_report.read", "problem_report.require_closed"]

  describe "the compiled catalogue" do
    test "the family declares exactly the two entries and both are in the catalogue" do
      assert Enum.map(ProblemReportFamily.entries(), & &1.name) == @names

      for name <- @names do
        assert {:ok, %Entry{name: ^name}} = Catalog.fetch(name)
      end
    end

    test "both entries are listed for the platform tenant and hidden from a company tenant" do
      platform = Enum.map(Catalog.list(platform_tenant?: true), & &1.name)
      company = Enum.map(Catalog.list(platform_tenant?: false), & &1.name)

      for name <- @names do
        assert name in platform, "#{name} is not listed for the platform tenant"
        refute name in company, "#{name} is visible to a company tenant"
      end
    end

    test "the entries ask for the platform atom of the owner inbox (D4)" do
      assert ProblemReportFamily.permission() == :ProblemReportsManage

      for name <- @names do
        {:ok, entry} = Catalog.fetch(name)

        assert entry.permission == :ProblemReportsManage
        assert entry.platform_tenant_only == true
        assert entry.family == :platform
      end

      # The atom is one of the compiled catalogue's own permission atoms, so the
      # activator evaluates it and the signed document records it.
      assert :ProblemReportsManage in Catalog.permission_atoms()
    end

    test "the catalogue validator accepts the family's own permission" do
      assert Entry.validate_catalogue!(ProblemReportFamily.entries()) == :ok
    end
  end

  describe "what the entries declare" do
    test "the report id is a start input and never a person's value" do
      for name <- @names do
        {:ok, entry} = Catalog.fetch(name)

        assert [
                 %Entry.Input{
                   name: "report_id",
                   type: :uuid,
                   required: true,
                   source_class: :start
                 }
               ] = entry.inputs

        refute Entry.write_like?(entry)
        assert Enum.all?(entry.side_effects, &(&1.class == :read))
      end
    end

    test "the read answers the status and the number; the closed check answers nothing" do
      {:ok, read} = Catalog.fetch("problem_report.read")
      {:ok, closed} = Catalog.fetch("problem_report.require_closed")

      assert Enum.map(read.outputs, & &1.name) == ["report_status", "report_number"]
      assert closed.outputs == []
    end

    test "both entries are keyed by the report, so a repeat is the same call" do
      for name <- @names do
        {:ok, entry} = Catalog.fetch(name)

        assert entry.idempotency_key == ["report_id"]
      end
    end
  end
end

defmodule Letflow.Release.RestoreCheckTest do
  @moduledoc """
  T-3441 (P2) -- `Letflow.Release.RestoreCheck`: the operator's check of ONE restored
  tenant schema against a backup manifest.

  The load-bearing assertions are the first two: the statement inside the module is the
  statement of `scripts/backup/manifest.sql` TEXT for text (with psql's `:'only'` variable
  replaced by a bind parameter), and the lines the check prints are the lines that
  statement prints for the same schema. The copy inside the module therefore cannot drift
  from the manifest it is checked against.
  """

  use Letflow.DataCase, async: false

  import ExUnit.CaptureIO
  import Ecto.Query, only: [from: 2]

  alias Letflow.Release
  alias Letflow.Release.RestoreCheck
  alias Letflow.Repo
  alias Letflow.TenantFixture

  @manifest_path Path.expand("../../../scripts/backup/manifest.sql", __DIR__)

  # The manifest's own keys for one schema, in the order the manifest sorts them
  # (`ORDER BY line COLLATE "C"`).
  @manifest_keys ~w(events events_archive ledger_balance ledger_entry ledger_leg
                    ledger_pairs ledger_replay ledger_replay_diff modules)

  defp opts, do: [halt: false, start: false]
  defp opts(extra), do: Keyword.merge(opts(), extra)

  # The FILE's statement, with psql's variable syntax replaced by a bind parameter --
  # the same substitution the module's copy makes.
  defp manifest_sql do
    @manifest_path
    |> File.read!()
    |> statement()
    |> String.replace(":'only'", "$1::text")
  end

  # The statement of the file: everything from "WITH s AS (" to the end, without the
  # trailing semicolon psql wants and the release does not.
  defp statement(text) do
    [_header, rest] = String.split(text, "WITH s AS (", parts: 2)
    statement = ("WITH s AS (" <> rest) |> String.trim()
    String.trim_trailing(statement, ";") |> String.trim()
  end

  defp manifest_lines(schema_name) do
    %{rows: rows} = Repo.query!(manifest_sql(), [schema_name])
    Enum.map(rows, fn [line] -> line end)
  end

  defp key_of(line), do: line |> String.split("=", parts: 2) |> hd()

  describe "run/2" do
    test "the statement is the statement of scripts/backup/manifest.sql, verbatim" do
      # The drift guard: the copy inside the module is the FILE's statement with the
      # same substitution, so the lines it prints are the manifest's lines by
      # construction and not by coincidence. Only the heredoc's trailing newline is
      # trimmed -- every other character must be equal.
      assert String.trim_trailing(RestoreCheck.manifest_sql()) == manifest_sql()
    end

    test "the lines are the lines manifest.sql prints for the same schema" do
      %{schema_name: schema} = TenantFixture.provisioned_tenant!(slug_prefix: "t3441-check")

      assert {:ok, summary} = RestoreCheck.run(schema)

      assert summary.manifest_lines == manifest_lines(schema)

      assert Enum.map(summary.manifest_lines, &key_of/1) ==
               Enum.map(@manifest_keys, &"#{schema}.#{&1}")

      # the counts are real counts of the fixture tenant's own tables
      events_line = Enum.find(summary.manifest_lines, &(key_of(&1) == "#{schema}.events"))
      assert events_line =~ ~r/\A#{schema}\.events=\d+\z/
    end

    test "the two facts the manifest does not carry: the table count and the own version" do
      %{schema_name: schema} = TenantFixture.provisioned_tenant!(slug_prefix: "t3441-facts")

      assert {:ok, summary} = RestoreCheck.run(schema)

      assert summary.table_count == table_count(schema)
      assert summary.migration_version == tenant_version(schema)
      assert summary.migration_version > 0

      lines = RestoreCheck.format_lines(summary)

      assert Enum.take(lines, -2) == [
               "check.table_count=#{summary.table_count}",
               "check.migration_version=#{summary.migration_version}"
             ]

      # the manifest lines stay the first ones, so `grep "^<schema>\."` takes exactly them
      assert Enum.take(lines, length(summary.manifest_lines)) == summary.manifest_lines
    end

    test "a schema name outside the registry is refused and never executed" do
      evil = ~s(x"; DROP TABLE public.tenants; --)
      before = Repo.query!("SELECT count(*) FROM public.tenants").rows

      assert {:error, :not_in_registry} = RestoreCheck.run(evil)
      assert {:error, :not_in_registry} = RestoreCheck.run("public")

      {result, out} = with_io(fn -> Release.restore_check(evil, opts()) end)

      assert {:error, :not_in_registry} = result
      assert out =~ "ERROR not_in_registry"
      refute out =~ "DROP TABLE"

      assert Repo.query!("SELECT count(*) FROM public.tenants").rows == before
    end

    test "a failed registry read is a token, never an exception" do
      # a NUL byte makes PostgreSQL itself refuse the registry read, the FIRST query of the check
      name = "tenant_" <> <<0>>

      assert {:error, :schema_unreadable} = RestoreCheck.run(name)

      {result, out} = with_io(fn -> Release.restore_check(name, opts()) end)

      assert {:error, :schema_unreadable} = result
      assert out == "ERROR schema_unreadable\n"
    end

    test "a manifest that does not match names the differing keys" do
      %{schema_name: schema} = TenantFixture.provisioned_tenant!(slug_prefix: "t3441-diff")

      {:ok, summary} = RestoreCheck.run(schema)
      wrong = Enum.map(summary.manifest_lines, &"#{key_of(&1)}=999999999")

      {:ok, summary} = RestoreCheck.run(schema, manifest: wrong)
      assert summary.mismatches == Enum.map(@manifest_keys, &"#{schema}.#{&1}")

      {result, out} = with_io(fn -> Release.restore_check(schema, opts(manifest: wrong)) end)

      assert {:error, :manifest_differs} = result
      assert out =~ "ERROR manifest_differs"
      assert out =~ "#{schema}.events"
    end
  end

  defp table_count(schema_name) do
    %{rows: [[count]]} =
      Repo.query!(
        "SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace " <>
          "WHERE n.nspname = $1 AND c.relkind IN ('r', 'p')",
        [schema_name]
      )

    count
  end

  defp tenant_version(schema_name) do
    Repo.one(from(m in "schema_migrations", prefix: ^schema_name, select: max(m.version))) || 0
  end
end

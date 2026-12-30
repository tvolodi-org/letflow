defmodule Letflow.Docs.RolesOnFlipDocsTest do
  @moduledoc """
  REQ-519 slice 2f-b (GH #2535), GH #2883: rules that hold the scope-enforcement documents to the
  code and protect the enforcement flag.

    * every gate code and every threshold setting the code has is documented in the operator
      procedure of `docs/roles.md`;
    * SQL that writes the flag or an audit row appears nowhere in `docs/` except in the single
      last-resort block of the runbook, and that block writes the audit row before the column;
    * the break-glass task moduledoc and `run/5` doc string require the ticket id as the reason
      prefix.

  No database: `async: true`.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  @operator_heading "## Turning scope enforcement on and off (operator procedure)"
  @runbook "docs/runbooks/scope-enforcement-on.md"

  # Any SQL that writes the flag or an audit row.
  @sql_snippet ~r/INSERT\s+INTO\s+\S*audit_entries|UPDATE\s+(public\.)?tenants\s+SET/i

  defp read(path), do: path |> File.read!() |> String.replace("\r\n", "\n")

  # The text between `heading` and the next `## ` heading (or the end), without the heading line.
  defp section(text, heading) do
    [_before, rest] = String.split(text, heading <> "\n", parts: 2)
    rest |> String.split(~r/\n## /, parts: 2) |> hd()
  end

  defp flat(text), do: String.replace(text, ~r/\s+/, " ")

  defp strip_sql_blocks(text), do: Regex.replace(~r/```sql\n.*?\n```/s, text, "")

  test "every gate code and threshold setting of the code is documented in the operator procedure" do
    body = section(read("docs/roles.md"), @operator_heading)

    [_, type] =
      Regex.run(
        ~r/@type on_precondition ::((?:\s*\|?\s*:\w+)+)/,
        read("lib/letflow/scope_enforcement/on_gate.ex")
      )

    codes = ~r/:(\w+)/ |> Regex.scan(type, capture: :all_but_first) |> List.flatten()
    assert codes != []

    for code <- codes,
        do: assert(body =~ "`#{code}`", "the code #{code} is not documented")

    settings =
      ~r/:(scope_shadow_min_\w+)/
      |> Regex.scan(read("lib/letflow/scope_enforcement/shadow_window.ex"),
        capture: :all_but_first
      )
      |> List.flatten()
      |> Enum.uniq()

    assert settings != []

    for setting <- settings,
        do: assert(body =~ "`#{setting}`", "the setting #{setting} is not documented")
  end

  test "the break-glass doc strings require the ticket id as the reason prefix" do
    {:docs_v1, _, _, _, %{"en" => task_doc}, _, _} =
      Code.fetch_docs(Mix.Tasks.Letflow.ScopeEnforcement.BreakGlass)

    assert flat(task_doc) =~ "MUST start with the incident ticket id"
    assert flat(task_doc) =~ "<ticket id>: <short reason>"

    {:docs_v1, _, _, _, _, _, docs} = Code.fetch_docs(Letflow.Release.ScopeBreakGlass)

    run_doc =
      Enum.find_value(docs, fn
        {{:function, :run, 5}, _, _, %{"en" => doc}, _} -> doc
        _other -> nil
      end)

    assert flat(run_doc) =~ "MUST start with the incident ticket id"
    assert flat(run_doc) =~ "<ticket id>: <short reason>"
  end

  test "the flag / audit SQL appears nowhere in docs/ except inside the single last-resort block of the runbook" do
    # built from parts: not a path literal for the CI path-filter guard
    docs = Path.wildcard(Path.join(["docs", "**", "*.md"]))
    assert length(docs) > 50

    offenders =
      for path <- docs,
          text = read(path),
          text = if(path == @runbook, do: strip_sql_blocks(text), else: text),
          Regex.match?(@sql_snippet, text),
          do: path

    assert offenders == []

    # the one block of the runbook writes the audit row before the column
    assert [[sql]] = Regex.scan(~r/```sql\n(.*?)\n```/s, read(@runbook), capture: :all_but_first)
    assert {insert_at, _} = :binary.match(sql, "INSERT INTO %I.audit_entries")
    assert {update_at, _} = :binary.match(sql, "UPDATE public.tenants")
    assert insert_at < update_at

    # live: the same scan reports a seeded doc, and the block itself is excluded only in the runbook
    assert Regex.match?(@sql_snippet, "UPDATE tenants SET scope_enforcement = 'off'")
    assert Regex.match?(@sql_snippet, "INSERT INTO t.audit_entries (id)")
    refute Regex.match?(@sql_snippet, strip_sql_blocks("```sql
UPDATE public.tenants SET x = 1;
```
"))
  end
end

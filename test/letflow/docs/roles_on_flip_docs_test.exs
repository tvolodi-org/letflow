defmodule Letflow.Docs.RolesOnFlipDocsTest do
  @moduledoc """
  REQ-519 slice 2f-b (GH #2535), GH #2883: rules that hold the scope-enforcement documents to the
  code and protect the enforcement flag.

    * every gate code and every threshold setting the code has is documented in the operator
      procedure of `docs/roles.md`;
    * SQL that writes the flag or an audit row appears nowhere in `docs/` except in the single
      last-resort block of the runbook, and that block writes the audit row before the column;
    * the break-glass task moduledoc and `run/5` doc string require the ticket id as the reason
      prefix;
    * the item of "What `on` means in production today" that says what `on` delivers on the data
      path names every module that declares scope (the modules of the production configuration
      whose manifest carries `scope_declarations`), says what a scoped caller reads (the rows of
      its subtree of the declared types, nothing of the undeclared ones, the `:tenant_wide` types
      in full), and the two documents carry the same item; no live page of `docs/` repeats the
      sentence that no module declares scope.

  No database: `async: true`.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  @operator_heading "## Turning scope enforcement on and off (operator procedure)"
  @runbook "docs/runbooks/scope-enforcement-on.md"
  @on_means_heading "## What `on` means in production today"

  # Any SQL that writes the flag or an audit row.
  @sql_snippet ~r/INSERT\s+INTO\s+\S*audit_entries|UPDATE\s+(public\.)?tenants\s+SET/i

  defp read(path), do: path |> File.read!() |> String.replace("\r\n", "\n")

  # The modules of the PRODUCTION configuration that declare scope, from their compiled
  # manifests: pure, no database and no tenant. The test-only fixture modules are not
  # registered in `config/config.exs`, so they are not part of the set.
  defp declaring_production_modules do
    config = Config.Reader.read!("config/config.exs", env: :prod, target: :host)

    for module <- get_in(config, [:letflow, :modules]),
        manifest = module.manifest(),
        declarations = Map.get(manifest, :scope_declarations, %{}),
        map_size(declarations) > 0,
        do: manifest.id
  end

  # Item 3 of "What `on` means in production today": the numbered item that says what `on`
  # delivers on the data path.
  defp on_means_item(text) do
    section(text, @on_means_heading)
    |> String.split("\n")
    |> Enum.find(&String.starts_with?(&1, "3. "))
  end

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

  test "the item that says what `on` delivers names every module that declares scope" do
    declaring = declaring_production_modules()
    assert declaring != []

    for path <- ["docs/roles.md", @runbook] do
      item = on_means_item(read(path))
      assert item, "#{path}: item 3 of #{@on_means_heading} is missing"

      for id <- declaring do
        assert Regex.match?(~r/\b#{Regex.escape(id)}\b/, item),
               "#{path}: the module #{id} declares scope, but item 3 does not name it"
      end
    end
  end

  test "the item says what a scoped caller meets: its subtree, nothing of the undeclared, the masters in full" do
    for path <- ["docs/roles.md", @runbook] do
      item = on_means_item(read(path))

      assert item =~ "subtree", "#{path}: the item does not say what a scoped caller reads"

      assert item =~ "undeclared",
             "#{path}: the item does not say what happens to the undeclared types"

      assert item =~ ":tenant_wide",
             "#{path}: the item does not say that the reference data stays readable in full"

      assert item =~ "exam module declares nothing",
             "#{path}: the item does not name the module that declares nothing"
    end
  end

  test "the two documents carry the same item 3" do
    assert on_means_item(read("docs/roles.md")) == on_means_item(read(@runbook))
  end

  test "no live page of the tree repeats the sentence that no module declares scope" do
    for path <- ["docs/roles.md", @runbook] do
      text = read(path)

      refute text =~ ~r/no installed module declares scope/i
      refute text =~ "does NOT deliver data-level scoping"
    end

    # The dated audit records under docs/status/item-audit-*.md quote the sentence as the
    # leftover their audit found; they are bound to the revision they were read at. No other
    # page of docs/ states it.
    offenders =
      for path <- Path.wildcard(Path.join(["docs", "**", "*.md"])),
          not String.starts_with?(path, "docs/status/item-audit-"),
          read(path) =~ ~r/no installed module declares scope/i,
          do: path

    assert offenders == []
  end
end

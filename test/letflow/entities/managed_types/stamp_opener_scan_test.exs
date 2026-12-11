defmodule Letflow.Entities.ManagedTypes.StampOpenerScanTest do
  @moduledoc """
  GH #2596 T-11, design `lib/letflow/design/gh2596-exam-managed-types.md` section 4.3 (spec
  `test/specs/GH2596-exam-managed.md`): the AST scan that pins WHO may open the database stamp
  exception (`current_setting('letflow.managed_by_stamp', true)` in the trigger function).

  **This is a tripwire, not a security boundary (SECURITY F-2).** It makes a NEW opener a reviewed
  test change. Any raw-SQL code running as the application DB role can still call `set_config` (a
  custom setting needs no privilege) or `DISABLE TRIGGER`, exactly as before GH #2596; no test here
  can prevent that.

  Five assertions over `lib/`, `priv/` (migrations, seeds), `scripts/` and `config/` (AST, via
  `Code.string_to_quoted/2`, not a text grep: a comment naming a function is not a call), each a
  pure function over `[{path, ast}]` so the synthetic negatives feed the SAME detector as the
  real-tree tests:

    1. the fragment `managed_by_stamp`, or a string literal ending in `letflow.` (the start of a
       concatenated or interpolated setting name), appears only in `stamp.ex` and the new
       migration. The walk covers string literals of EVERY form: plain strings, heredocs, sigils
       (`~s`, `~S`, `~r`...), charlists and `fragment/1` literals. (The migration's FILE NAME
       `..._allow_exam_managed_by_stamp.exs` in `TenantProvisioning`'s manifest is the one
       permitted other occurrence and is stripped before the check.)
    2. every `Repo.query`/`Repo.query!`/`Ecto.Adapters.SQL.query`/`query!` call whose SQL argument
       is not a compile-time string literal sits in a file of `@dynamic_sql_files`.
    3. `set_config` occurs in `lib/` string literals only in the files of the `@set_config_files`
       MAP, and there only with a LITERAL setting name (`set_config('name', ...)`, never
       `set_config($1, ...)`) that is in THAT FILE's entry. The map is minimal (exactly the names each
       file sets today, not a union): `letflow.managed_by_stamp` only in `stamp.ex`, the timeouts
       elsewhere, `number_sequences.ex` (the transaction-local `letflow.number_return` window of a
       cancelled document's number return, BP-PLATFORM-32), and `scope_enforcement.ex` (the GH #2883 break-glass) may set ONLY `lock_timeout`
       (auditor ruling on PR #2894: an allow-listed file may not set a name outside its entry).
    4. `Stamp.run/1` and `Stamp.run_tenant/2` are referenced (call, capture, `apply`) only from
       `lib/letflow/release/managed_types.ex` and the two Mix tasks.
    5. no `update_all`/`update` touching `:managed_by`, and no SQL literal updating it, outside
       `stamp.ex` and the insert-time stamping files.

  and `DISABLE TRIGGER`, `session_replication_role` and `ALTER TABLE ... DISABLE` appear in no
  scanned string literal and no `.sql`/`.sh` file.

  Pure file reads, so `async: true`.
  """

  use ExUnit.Case, async: true

  @stamp "lib/letflow/entities/managed_types/stamp.ex"
  @migration "priv/repo/migrations/20261016120001_allow_exam_managed_by_stamp.exs"
  # GH #2680 slice 3: the sixteen-name exception, the second and last opener of the setting.
  @migration_authoring "priv/repo/migrations/20261024120001_allow_exam_authoring_managed_by_stamp.exs"
  @step_writes "lib/letflow/entities/step_writes.ex"
  # GH #2682 PR a: the exam snapshot rollout bounds its definition writes with the same
  # literal `lock_timeout` / `statement_timeout` settings (never the stamp setting).
  @snapshot_rollout "lib/letflow/modules/exam/snapshot/rollout.ex"
  # GH #2706 PR-2 / GH #2868: `Engine.Contention` holds the statements that bound lock waits with the literal `lock_timeout`
  # setting (value bound as a parameter, never the stamp setting).
  @contention "lib/letflow/engine/contention.ex"
  # GH #2883: the operator break-glass sets a transaction-local `lock_timeout` with a bound parameter and
  # a literal setting name (reviewed by SECURITY-REVIEWER, fresh-packet code gate).
  @scope_enforcement "lib/letflow/scope_enforcement.ex"
  @release "lib/letflow/release/managed_types.ex"
  @mix_stamp "lib/mix/tasks/letflow.stamp_managed_types.ex"
  @mix_inventory "lib/mix/tasks/letflow.managed_types_tamper_inventory.ex"

  # Assertion 1: the only files whose string literals may carry the setting name.
  @opener_files [@stamp, @migration, @migration_authoring]
  # Assertion 2: the files that build SQL text at runtime today. Regenerated from the tree by
  # TEST-DESIGNER for GH #2596 (the first run of this assertion printed exactly these sixteen);
  # adding a file here is a reviewed diff. `stamp.ex` is listed because the design names it; its
  # own queries are literals, so it is not currently found.
  #
  # T-2693: every entry below carries EXACTLY ONE safety reason, and the per-site table (every
  # dynamic-SQL site of the tree, with the reason it is safe) is in
  # `docs/security-probes/dynamic-sql-sites.md`. The shorthand in the reasons: (M) module-attribute
  # constants only, (I) a quoted identifier whose value is a server-derived name, (B) bound
  # parameters, (F) Postgres `format` on bound values.
  @dynamic_sql_files [
    # listed by the design for GH #2596; its own statements are literals, so the scan finds no site in it.
    @stamp,
    # (M) module-attribute constants only: the two `SET LOCAL` timeouts.
    "lib/letflow/engine.ex",
    # (I+B) the registered column names are quoted as identifiers; every value is bound.
    "lib/letflow/entities/record/live_projection.ex",
    # (I+B) the tenant schema and the `DDL.valid_identifier?`-checked table name are quoted; values are bound.
    "lib/letflow/entities/record/projector.ex",
    # (M) module-attribute constants only: the two `SET LOCAL` timeouts.
    "lib/letflow/entities/step_writes.ex",
    # (I+B) the tenant schema and this module's own partition/constraint names are quoted; values are bound where DDL allows it.
    "lib/letflow/event_store/partition_maintenance.ex",
    # (M+I+B) module-attribute savepoint names; quoted schema/table names; the event types are bound.
    "lib/letflow/event_store/retention_operations.ex",
    # (M) module-attribute constant only: the `SET LOCAL` lock timeout.
    "lib/letflow/identity.ex",
    # (M) module-attribute constant only: the `SET LOCAL` lock timeout.
    "lib/letflow/identity/pending_admin_grants.ex",
    # (F) the statement text is built by Postgres `format` with `%I` from bound parameters (REQ-710).
    "lib/letflow/ledger/storage/ddl.ex",
    # (I+B) the prefix is checked against `@prefix_re` and quoted; the node id is bound (REQ-646 A3b).
    "lib/letflow/modules/locations/tree.ex",
    # (M) module-attribute constants only: the two `SET LOCAL` timeouts (REQ-770).
    "lib/letflow/module_upgrade/apply.ex",
    # (M) module-attribute constants only: the two `SET LOCAL` timeouts (RU-S5).
    "lib/letflow/module_upgrade/rollback.ex",
    # (I) the tenant prefix is quoted; the table names are literals; no values.
    "lib/letflow/ordering/metrics.ex",
    # (I+B) the tenant prefix is quoted; the timeout and the correlation id are bound.
    "lib/letflow/ordering/sweeper.ex",
    # (M+F+B) T-3441: the manifest statement is a module-attribute constant; the schema comes
    # from the registry and is bound, and the identifiers inside the statement are quoted by
    # Postgres `format('%I')` from the registry's own names.
    "lib/letflow/release/restore_check.ex",
    # (I) the pool's own minted sandbox schema name, quoted.
    "lib/letflow/sandbox_pool.ex",
    # (I+B) the pool-minted sandbox schema and the allow-listed fixture table are quoted; the row JSON is bound.
    "lib/letflow/sandbox_pool/fixture_loader.ex",
    # (I) the tenant schema accepted by `tenant_id_for_schema_name/1` is quoted; the table is a literal.
    "lib/letflow/scope_node_paths.ex",
    # (I+B) the tenant schema (registered `tenant_` <> 32 hex) and the registered DDL names are quoted; every value is bound.
    "lib/letflow/tenant_provisioning.ex",
    # (I) the registered `tenant_` <> 32 hex schema name is quoted (REQ-580).
    "lib/letflow/tenant_purge.ex",
    # (I+B) the migration's own tenant schema is quoted; the tenant id is bound.
    "priv/repo/migrations/20260926010001_backfill_exam_tenant_modules.exs",
    # (I) the migration's own tenant schema is quoted; no values.
    "priv/repo/migrations/20261015025331_create_role_scope_grants.exs",
    # (I) the migration's own tenant schema is quoted; no values (REQ-517 2a).
    "priv/repo/migrations/20261018100001_add_scope_node_fkey_to_role_scope_grants.exs"
  ]
  # Assertion 3: file => the ONLY setting names its `set_config('name', ...)` literals may use. Minimal:
  # derived from the literals in each file today (the real-tree test pins equality, not a subset).
  @set_config_files %{
    @step_writes => ~w(lock_timeout statement_timeout),
    @stamp => ~w(letflow.managed_by_stamp lock_timeout statement_timeout),
    @snapshot_rollout => ~w(lock_timeout statement_timeout),
    @contention => ~w(lock_timeout),
    @scope_enforcement => ~w(lock_timeout),
    "lib/letflow/ledger/reconcile.ex" => ~w(statement_timeout),
    "lib/letflow/number_sequences.ex" => ~w(letflow.number_edit letflow.number_return)
  }
  # Assertion 4
  @stamp_callers [@release, @mix_stamp, @mix_inventory]
  # Assertion 5: the insert-time stamping path (as it stands) plus the platform stamp.
  @managed_by_writers [
    @stamp,
    "lib/letflow/entities/entity_definition.ex",
    "lib/letflow/entities/definitions.ex",
    "lib/letflow/definitions/solution_pack.ex",
    "lib/letflow/modules/installs.ex"
  ]

  @forbidden_ddl [
    ~r/DISABLE\s+TRIGGER/i,
    ~r/session_replication_role/i,
    ~r/ALTER\s+TABLE[^;]*\bDISABLE\b/i
  ]

  setup_all do
    {:ok, files: real_files(), plain_files: plain_files()}
  end

  # ── scan set ────────────────────────────────────────────────────────────────────────────────

  defp real_files do
    paths =
      Path.wildcard("lib/**/*.ex") ++
        Path.wildcard("priv/**/*.{ex,exs}") ++
        Path.wildcard("scripts/**/*.{ex,exs}") ++ Path.wildcard("config/**/*.{ex,exs}")

    for path <- Enum.sort(paths) do
      {path, path |> File.read!() |> Code.string_to_quoted!(file: path)}
    end
  end

  defp plain_files do
    for path <-
          Enum.sort(
            Path.wildcard("priv/**/*.{sql,sh}") ++
              Path.wildcard("scripts/**/*.{sql,sh,ps1}") ++ Path.wildcard("config/**/*.{sql,sh}")
          ),
        do: {path, File.read!(path)}
  end

  defp synthetic(sources) do
    for {path, source} <- sources,
        do: {path, Code.string_to_quoted!(source, file: path, emit_warnings: false)}
  end

  # ── AST helpers ─────────────────────────────────────────────────────────────────────────────

  # Every string literal of every form: plain strings, heredocs and the binary parts of
  # interpolations and sigils are all binaries in the AST; charlists are lists of integers.
  defp literals(ast) do
    {_ast, acc} =
      Macro.prewalk(ast, [], fn
        node, acc when is_binary(node) ->
          {node, [node | acc]}

        [_ | _] = node, acc ->
          if Enum.all?(node, &is_integer/1) and List.ascii_printable?(node),
            do: {node, [List.to_string(node) | acc]},
            else: {node, acc}

        node, acc ->
          {node, acc}
      end)

    Enum.reverse(acc)
  end

  # The migration's file name inside TenantProvisioning's manifest is not the setting.
  defp strip_known(literal),
    do: String.replace(literal, ~r/allow_exam_(authoring_)?managed_by_stamp/, "")

  defp opener_literal?(literal) do
    stripped = strip_known(literal)
    String.contains?(stripped, "managed_by_stamp") or String.ends_with?(stripped, "letflow.")
  end

  # Assertion 1: paths with an opener literal, minus the allowed ones.
  defp opener_files(files),
    do: for({path, ast} <- files, Enum.any?(literals(ast), &opener_literal?/1), do: path)

  defp opener_violations(files), do: opener_files(files) -- @opener_files

  # Calls as {name, receiver_segments | nil, args}.
  defp calls(ast) do
    {_ast, acc} =
      Macro.prewalk(ast, [], fn
        {{:., _, [receiver, name]}, _, args} = node, acc when is_atom(name) and is_list(args) ->
          {node, [{name, receiver_segments(receiver), args} | acc]}

        {name, _, args} = node, acc when is_atom(name) and is_list(args) ->
          {node, [{name, nil, args} | acc]}

        node, acc ->
          {node, acc}
      end)

    Enum.reverse(acc)
  end

  defp receiver_segments({:__aliases__, _, segments}), do: segments
  defp receiver_segments({name, _, ctx}) when is_atom(name) and is_atom(ctx), do: [{:var, name}]
  defp receiver_segments(atom) when is_atom(atom), do: [atom]
  defp receiver_segments(_computed), do: [:__dynamic__]

  # Piped calls: `a |> f(b)` is `f(a, b)`.
  defp normalize_pipes(ast) do
    Macro.postwalk(ast, fn
      {:|>, _, [lhs, {fun, meta, args}]} when is_list(args) -> {fun, meta, [lhs | args]}
      node -> node
    end)
  end

  defp literal_sql?(node) when is_binary(node), do: true
  defp literal_sql?({:<<>>, _, parts}), do: Enum.all?(parts, &is_binary/1)

  defp literal_sql?({sigil, _, [{:<<>>, _, parts}, _mods]}) when is_atom(sigil),
    do: String.starts_with?(Atom.to_string(sigil), "sigil_") and Enum.all?(parts, &is_binary/1)

  defp literal_sql?(_other), do: false

  defp repo_receiver?(receiver),
    do: receiver in [[:Repo], [:Letflow, :Repo], [{:var, :repo}], [{:var, :repo_module}]]

  defp sql_receiver?(receiver),
    do: receiver in [[:Ecto, :Adapters, :SQL], [:SQL], [:Letflow, :Ecto, :Adapters, :SQL]]

  # Assertion 2: files with a query call whose SQL text is not a literal. `Repo.query(sql, ...)`
  # carries the SQL first; `Ecto.Adapters.SQL.query(repo, sql, ...)` second.
  defp sql_text_argument(receiver, args) do
    cond do
      repo_receiver?(receiver) -> List.first(args)
      sql_receiver?(receiver) -> Enum.at(args, 1)
      true -> nil
    end
  end

  defp dynamic_sql_files(files) do
    for {path, ast} <- files,
        {name, receiver, args} <- calls(normalize_pipes(ast)),
        name in [:query, :query!],
        sql = sql_text_argument(receiver, args),
        not literal_sql?(sql),
        uniq: true,
        do: path
  end

  defp dynamic_sql_violations(files), do: dynamic_sql_files(files) -- @dynamic_sql_files

  # Assertion 3
  defp set_config_files(files),
    do: for({path, ast} <- files, Enum.any?(literals(ast), &set_config?/1), do: path)

  defp set_config?(literal), do: String.contains?(literal, "set_config")

  # The literal setting names of the `set_config('name', ...)` calls of one AST.
  defp set_config_names(ast) do
    for literal <- literals(ast),
        set_config?(literal),
        [name] <-
          Regex.scan(~r/set_config\(\s*'([A-Za-z_.]+)'/, literal, capture: :all_but_first),
        uniq: true,
        do: name
  end

  # `%{path => sorted names}` for the allow-listed files present in `files`.
  defp set_config_names_by_file(files) do
    for {path, ast} <- files, Map.has_key?(@set_config_files, path), into: %{} do
      {path, ast |> set_config_names() |> Enum.sort()}
    end
  end

  defp set_config_violations(files) do
    outside = Enum.reject(set_config_files(files), &Map.has_key?(@set_config_files, &1))

    outside_entry =
      for {path, ast} <- files,
          allowed = Map.get(@set_config_files, path),
          set_config_names(ast) -- allowed != [],
          do: path

    non_literal_name =
      for {path, ast} <- files,
          Map.has_key?(@set_config_files, path),
          literal <- literals(ast),
          set_config?(literal),
          opens = length(Regex.scan(~r/set_config\(/, literal)),
          literal_names = length(Regex.scan(~r/set_config\(\s*'[A-Za-z_.]+'/, literal)),
          opens != literal_names,
          uniq: true,
          do: path

    Enum.uniq(outside ++ non_literal_name ++ outside_entry)
  end

  # Assertion 4: references to Stamp.run / Stamp.run_tenant (call, capture, apply).
  defp stamp_receiver?(receiver),
    do: is_list(receiver) and receiver != [] and List.last(receiver) == :Stamp

  defp stamp_reference_files(files) do
    for {path, ast} <- files,
        path != @stamp,
        stamp_reference?(normalize_pipes(ast)),
        do: path
  end

  defp stamp_reference?(ast) do
    direct =
      Enum.any?(calls(ast), fn
        {fun, receiver, _args} when fun in [:run, :run_tenant] ->
          stamp_receiver?(receiver)

        {:apply, _recv, [module, fun, _args]} ->
          stamp_alias?(module) and fun in [:run, :run_tenant]

        _other ->
          false
      end)

    {_ast, captured?} =
      Macro.prewalk(ast, false, fn
        {:&, _, [{:/, _, [{{:., _, [receiver, fun]}, _, []}, _arity]}]} = node, acc
        when fun in [:run, :run_tenant] ->
          {node, acc or stamp_receiver?(receiver_segments(receiver))}

        node, acc ->
          {node, acc}
      end)

    direct or captured?
  end

  defp stamp_alias?({:__aliases__, _, segments}), do: stamp_receiver?(segments)

  defp stamp_alias?(atom) when is_atom(atom),
    do: String.ends_with?(Atom.to_string(atom), ".Stamp")

  defp stamp_alias?(_other), do: false

  defp stamp_caller_violations(files), do: stamp_reference_files(files) -- @stamp_callers

  # Assertion 5: update_all/update touching :managed_by, or an UPDATE ... managed_by SQL literal.
  defp touches_managed_by?(ast) do
    {_ast, found?} =
      Macro.prewalk(ast, false, fn
        :managed_by, _acc -> {:managed_by, true}
        node, acc -> {node, acc}
      end)

    found?
  end

  defp managed_by_write_files(files) do
    for {path, ast} <- files, managed_by_write?(normalize_pipes(ast)), do: path
  end

  defp managed_by_write?(ast) do
    update_call? =
      Enum.any?(update_nodes(ast), &touches_managed_by?/1)

    sql_literal? =
      Enum.any?(literals(ast), &Regex.match?(~r/UPDATE[^;]*\bSET\b[^;]*\bmanaged_by\b/is, &1))

    update_call? or sql_literal?
  end

  # Subtrees rooted at an update/update_all call or at a `update:` / `set:` keyword value.
  defp update_nodes(ast) do
    {_ast, acc} =
      Macro.prewalk(ast, [], fn
        {{:., _, [_receiver, fun]}, _, _args} = node, acc
        when fun in [:update_all, :update, :update!] ->
          {node, [node | acc]}

        {fun, _, [_ | _]} = node, acc when fun in [:update_all, :update_all!] ->
          {node, [node | acc]}

        {key, value} = node, acc when key in [:update, :set] and is_list(value) ->
          {node, [value | acc]}

        node, acc ->
          {node, acc}
      end)

    acc
  end

  defp managed_by_write_violations(files),
    do: managed_by_write_files(files) -- @managed_by_writers

  # Forbidden DDL in any string literal.
  defp forbidden_ddl_files(files) do
    for {path, ast} <- files,
        Enum.any?(literals(ast), fn literal ->
          Enum.any?(@forbidden_ddl, &Regex.match?(&1, literal))
        end),
        do: path
  end

  # ── the real tree ───────────────────────────────────────────────────────────────────────────

  describe "T-11 real tree" do
    test "the scan set is non-vacuous", %{files: files} do
      paths = Enum.map(files, &elem(&1, 0))

      for required <- [
            @stamp,
            @migration,
            @migration_authoring,
            @step_writes,
            @release,
            @mix_stamp
          ] do
        assert required in paths, required
      end

      assert length(paths) > 300
    end

    test "1: the setting name is spelled only in stamp.ex and the new migration (and the manifest's file name is not a spelling)",
         %{files: files} do
      assert Enum.sort(opener_files(files)) == Enum.sort(@opener_files)
      assert opener_violations(files) == []
    end

    test "2: dynamic SQL text is built only in the reviewed files", %{files: files} do
      assert dynamic_sql_violations(files) == [],
             "a new non-literal Repo.query/SQL.query site: add it to @dynamic_sql_files only after review. " <>
               "Found: #{inspect(dynamic_sql_files(files))}"
    end

    test "3: set_config appears in lib/ only in the files of the map, with literal setting names that are in each file's entry (scope_enforcement.ex: lock_timeout only; the stamp setting: stamp.ex only)",
         %{files: files} do
      lib_only = Enum.filter(files, fn {path, _} -> String.starts_with?(path, "lib/") end)

      assert Enum.sort(set_config_files(lib_only)) == Enum.sort(Map.keys(@set_config_files))
      assert set_config_violations(lib_only) == []

      # the entries are minimal: exactly the names found today, not a union
      assert set_config_names_by_file(lib_only) ==
               Map.new(@set_config_files, fn {path, names} -> {path, Enum.sort(names)} end)

      stamp_setting = "letflow.managed_by_stamp"

      assert for({path, names} <- @set_config_files, stamp_setting in names, do: path) == [@stamp]
      assert @set_config_files[@scope_enforcement] == ["lock_timeout"]
    end

    test "4: Stamp.run and Stamp.run_tenant are referenced only from the release wrapper (and the Mix tasks)",
         %{files: files} do
      assert stamp_reference_files(files) == [@release]
      assert stamp_caller_violations(files) == []
    end

    test "5: managed_by is updated only by Stamp and the insert-time stamping files", %{
      files: files
    } do
      assert managed_by_write_violations(files) == []
      # Non-vacuity: Stamp's own update_all IS seen by the detector.
      {_path, stamp_ast} = Enum.find(files, &(elem(&1, 0) == @stamp))
      assert managed_by_write?(normalize_pipes(stamp_ast))
    end

    test "no scanned string literal or SQL/shell file disables a trigger, changes session_replication_role or runs ALTER TABLE ... DISABLE",
         %{files: files, plain_files: plain} do
      assert forbidden_ddl_files(files) == []

      for {path, text} <- plain, regex <- @forbidden_ddl do
        refute Regex.match?(regex, text), path
      end
    end
  end

  # ── synthetic negatives (the same detectors) ────────────────────────────────────────────────

  describe "T-11 synthetic negatives: assertion 1 (string literals of every form)" do
    test "a plain string, a concatenated name, an interpolated name, a heredoc, sigils, a charlist and a fragment literal each violate" do
      sources = [
        {"lib/a1.ex", ~s|x = "letflow.managed_by_stamp"|},
        {"lib/a2.ex", ~s|x = "letflow." <> suffix|},
        {"lib/a3.ex", ~S|x = "letflow.#{suffix}"|},
        {"lib/a4.ex", ~s|x = """
SELECT set_config('letflow.managed_by_stamp', 'exam', true)
"""|},
        {"lib/a5.ex", ~s|x = ~s(letflow.managed_by_stamp)|},
        {"lib/a6.ex", ~s|x = ~S(letflow.managed_by_stamp)|},
        {"lib/a7.ex", ~s|x = ~r/managed_by_stamp/|},
        {"lib/a8.ex", ~s|x = 'letflow.managed_by_stamp'|},
        {"lib/a9.ex",
         ~s|from(d in "t", where: fragment("current_setting('letflow.managed_by_stamp')"))|},
        {"priv/repo/seeds_x.exs",
         ~s|Repo.query!("SELECT set_config('letflow.managed_by_stamp','exam',true)")|}
      ]

      violations = sources |> synthetic() |> opener_violations() |> Enum.sort()
      assert violations == sources |> Enum.map(&elem(&1, 0)) |> Enum.sort()
    end

    test "the allowed files are not flagged; the manifest file-name literal is not a spelling; clean code is not flagged" do
      files =
        synthetic([
          {@stamp, ~s|x = "letflow.managed_by_stamp"|},
          {@migration, ~s|x = "current_setting('letflow.managed_by_stamp')"|},
          {"lib/letflow/tenant_provisioning.ex",
           ~s|x = "20261016120001_allow_exam_managed_by_stamp.exs"|},
          {"lib/clean.ex", ~s|x = "letflow" <> "-tenant"|}
        ])

      assert opener_violations(files) == []
    end
  end

  describe "T-11 synthetic negatives: assertion 2 (dynamic SQL sites)" do
    test "a variable, an interpolated string and an adapter call with a variable SQL violate; literals do not" do
      files =
        synthetic([
          {"lib/d1.ex", "Repo.query!(sql, [])"},
          {"lib/d2.ex", ~S|Repo.query("SELECT #{x}", [])|},
          {"lib/d3.ex", "Ecto.Adapters.SQL.query!(Repo, sql, [])"},
          {"lib/d4.ex", "sql |> Repo.query([])"},
          {"lib/ok1.ex", ~s|Repo.query!("SELECT 1", [])|},
          {"lib/ok2.ex", ~s|Repo.query!(~s(SELECT 1))|},
          {"lib/ok3.ex", ~s|Ecto.Adapters.SQL.query!(Repo, "SELECT 1", [])|},
          {"lib/ok4.ex", "Repo.query!(\"\"\"\nSELECT 1\n\"\"\")"}
        ])

      assert Enum.sort(dynamic_sql_violations(files)) == [
               "lib/d1.ex",
               "lib/d2.ex",
               "lib/d3.ex",
               "lib/d4.ex"
             ]
    end
  end

  describe "T-11 synthetic negatives: assertion 3 (set_config)" do
    test "set_config in a new file (any literal form), and a bound setting name inside an allowed file, violate" do
      files =
        synthetic([
          {"lib/s1.ex", ~s|Repo.query!("SELECT set_config('x', 'y', true)")|},
          {"lib/s2.ex",
           ~s|from(d in "t", where: fragment("set_config('x', 'y', true) = ?", d.a))|},
          {"lib/s3.ex", "x = \"\"\"\nSELECT set_config('x', 'y', true)\n\"\"\""},
          {"lib/s4.ex", ~s|x = ~s[SELECT set_config('x','y',true)]|},
          {@stamp, ~s|Repo.query!("SELECT set_config($1, $2, true)", [name, value])|},
          {@step_writes, ~s|Repo.query!("SELECT set_config('lock_timeout', $1, true)", [v])|},
          {"lib/ok.ex", ~s|x = "no setting here"|}
        ])

      assert Enum.sort(set_config_violations(files)) == [
               "lib/letflow/entities/managed_types/stamp.ex",
               "lib/s1.ex",
               "lib/s2.ex",
               "lib/s3.ex",
               "lib/s4.ex"
             ]
    end

    test "auditor tightening: a name outside a file's entry violates, per file (PR #2894)" do
      # (1) the stamp setting outside stamp.ex, here in scope_enforcement.ex
      stamp_elsewhere =
        synthetic([
          {@scope_enforcement,
           ~s|Repo.query!("SELECT set_config('letflow.managed_by_stamp', $1, true)", ["exam"])|}
        ])

      assert set_config_violations(stamp_elsewhere) == [@scope_enforcement]

      # ... and in each other allow-listed file that does not hold it today
      for path <- [@step_writes, @snapshot_rollout, @contention] do
        files =
          synthetic([
            {path, ~s|Repo.query!("SELECT set_config('letflow.managed_by_stamp', $1, true)", [])|}
          ])

        assert set_config_violations(files) == [path], path
      end

      # (2) scope_enforcement.ex setting any name other than lock_timeout
      for name <- ["statement_timeout", "search_path", "role", "x.y"] do
        files =
          synthetic([
            {@scope_enforcement, ~s|Repo.query!("SELECT set_config('#{name}', $1, true)", [v])|}
          ])

        assert set_config_violations(files) == [@scope_enforcement], name
      end

      # a second, forbidden name next to the allowed one still violates
      mixed =
        synthetic([
          {@scope_enforcement,
           ~s|Repo.query!("SELECT set_config('lock_timeout', $1, true)", [v])\nRepo.query!("SELECT set_config('statement_timeout', $1, true)", [v])|}
        ])

      assert set_config_violations(mixed) == [@scope_enforcement]

      # (3) a file not in the map violates (existing behaviour), also with an allowed name
      not_in_map =
        synthetic([
          {"lib/letflow/other.ex",
           ~s|Repo.query!("SELECT set_config('lock_timeout', $1, true)", [v])|}
        ])

      assert set_config_violations(not_in_map) == ["lib/letflow/other.ex"]

      # (4) a non-literal setting name still violates inside an allowed file
      non_literal =
        synthetic([
          {@scope_enforcement, ~s|Repo.query!("SELECT set_config($1, $2, true)", [name, v])|}
        ])

      assert set_config_violations(non_literal) == [@scope_enforcement]
    end

    test "the allowed names in the allowed files do not violate (the detector is not over-eager)" do
      files =
        synthetic([
          {@scope_enforcement,
           ~s|Repo.query!("SELECT set_config('lock_timeout', $1, true)", [v])|},
          {@stamp,
           ~s|Repo.query!("SELECT set_config('letflow.managed_by_stamp', $1, true)", ["exam"])|},
          {@contention, ~s|Repo.query!("SELECT set_config('lock_timeout', $1, true)", [v])|}
        ])

      assert set_config_violations(files) == []
    end
  end

  describe "T-11 synthetic negatives: assertion 4 (Stamp callers)" do
    test "a router calling Stamp.run, the qualified name, run_tenant, a capture and an apply each violate; the wrapper does not" do
      files =
        synthetic([
          {"lib/letflow/routers/r1.ex", "Stamp.run([])"},
          {"lib/letflow/routers/r2.ex",
           "Letflow.Entities.ManagedTypes.Stamp.run_tenant(schema, [])"},
          {"lib/letflow/routers/r3.ex", "f = &Stamp.run/1"},
          {"lib/letflow/routers/r4.ex", "apply(Stamp, :run, [[]])"},
          {"lib/letflow/routers/r5.ex", "[] |> ManagedTypes.Stamp.run()"},
          {@release, "Stamp.run(opts)"},
          {"lib/letflow/routers/ok.ex", "Other.run([]) && OwnerStamp.run_tenant(a, b)"}
        ])

      assert Enum.sort(stamp_caller_violations(files)) ==
               Enum.map(1..5, &"lib/letflow/routers/r#{&1}.ex")
    end
  end

  describe "T-11 synthetic negatives: assertion 5 (managed_by writes)" do
    test "update_all/update/Changeset forms touching :managed_by, and an UPDATE ... SET managed_by literal, violate; the allowed files and unrelated updates do not" do
      files =
        synthetic([
          {"lib/u1.ex", ~s|Repo.update_all(from(d in X), set: [managed_by: "exam"])|},
          {"lib/u2.ex",
           ~S'from(d in X, update: [set: [managed_by: "exam"]]) |> Repo.update_all([])'},
          {"lib/u3.ex", ~S'row |> Ecto.Changeset.change(managed_by: "exam") |> Repo.update()'},
          {"lib/u4.ex", ~s|Repo.query!("UPDATE t.entity_definitions SET managed_by = 'exam'")|},
          {@stamp, ~s|Repo.update_all(q, set: [managed_by: "exam"])|},
          {"lib/letflow/entities/definitions.ex", ~s|put_managed_by(changeset, module_id)|},
          {"lib/ok1.ex", ~s|Repo.update_all(q, set: [display_name: "x"])|}
        ])

      assert Enum.sort(managed_by_write_violations(files)) == [
               "lib/u1.ex",
               "lib/u2.ex",
               "lib/u3.ex",
               "lib/u4.ex"
             ]
    end
  end

  describe "T-11 synthetic negatives: forbidden DDL" do
    test "DISABLE TRIGGER, session_replication_role and ALTER TABLE ... DISABLE in any literal violate" do
      files =
        synthetic([
          {"lib/f1.ex", ~s|Repo.query!("ALTER TABLE x DISABLE TRIGGER y")|},
          {"lib/f2.ex", ~s|Repo.query!("SET session_replication_role = replica")|},
          {"lib/f3.ex", ~s|x = ~s(ALTER TABLE a DISABLE ROW LEVEL SECURITY)|},
          {"lib/ok.ex", ~s|Repo.query!("ALTER TABLE x ENABLE TRIGGER y")|}
        ])

      assert Enum.sort(forbidden_ddl_files(files)) == ["lib/f1.ex", "lib/f2.ex", "lib/f3.ex"]
    end
  end
end

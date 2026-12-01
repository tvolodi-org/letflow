defmodule Letflow.Release.RestoreCheck do
  @moduledoc """
  T-3441 (P2) -- the operator's check of ONE restored tenant schema against the backup
  manifest.

  A backup set carries, for every schema, the `key=value` lines
  `scripts/backup/manifest.sql` prints: row counts and digests only, never a record
  value. `scripts/backup/restore_test.sh` compares those lines with the ones the same
  query prints on the restored copy. This module is that comparison for the ONE-tenant
  live restore, on the live database, after the swap:

      bin/letflow eval 'Letflow.Release.restore_check("tenant_<32 hex>")'

  It prints the manifest lines of ONE schema, and two facts the manifest does not carry:
  the table count of the schema, and the migration version the tenant's OWN
  `schema_migrations` table records (the set's `schema_version` column is the GLOBAL
  version and says nothing about the tenant -- T-3408 Q3).

  ## The manifest query

  The statement below is the one of `scripts/backup/manifest.sql`, VERBATIM, with psql's
  `:'only'` variable replaced by a bind parameter (the release has no psql): the same
  statement the backup runs with `-v only=<schema>`, so the lines are the same lines.

  It is a copy, not the file itself: the release must not depend on the backup scripts'
  directory (they are installed on the host on their own). The copy cannot drift:
  `test/letflow/release/restore_check_test.exs` compares this module's statement with the
  FILE's own statement (after the same substitution) TEXT for text -- only the heredoc's
  trailing newline is trimmed -- and then compares the lines the two print for one
  schema.

  ## Why this file names the ledger tables

  The manifest's ledger lines (the replay digest of `scripts/backup/manifest.sql`) read the
  ledger tables of the schema: they count `ledger_entry`, `ledger_leg` and `ledger_balance`
  and digest the legs against the balances. So this file names them, and it is the ONE file
  outside `lib/letflow/ledger/` that does.

  REQ-620 criterion 12 keeps the ledger tables named by the ledger's own files, so that no
  second writer appears beside the one writer. The rule is about writers, and this module
  only reads: its two statements are a SELECT of counts and digests. The exception is
  carried by the rule's own tripwire (`test/letflow/migrations/ledger_replay_test.exs`,
  T-SEC-3) and it is FENCED there by an allowlist over this file's parsed source: the only
  Repo calls are `get_by` and `query!`, `query!` takes only the two statement attributes,
  each statement is pinned by its digest, and the other modules this file may call, alias or
  pass as a value are listed there. Anything else fails the tripwire, so a new call or a
  changed statement here is a decision about the fence.

  ## Scoping (INV-1, INV-6, INV-7)

  The operator names the schema, but the name is used only after the registry
  (`public.tenant_schemas`) has confirmed it: a name outside the registry is refused
  with a token and never reaches SQL. The manifest query itself reads the schema names
  from the registry, so the rows it counts are the registry's rows.

  ## Output (INV-4)

  Counts and digests only. A failure is a token (`not_in_registry`, `schema_unreadable`),
  never an exception string.
  """

  alias Letflow.Repo
  alias Letflow.TenantProvisioning
  alias Letflow.TenantProvisioning.Registration

  @manifest_sql """
  WITH s AS (
    SELECT schema_name FROM public.tenant_schemas WHERE $1::text IN ('', schema_name)
  ),
  counted AS (
    SELECT s.schema_name AS sn, t.name AS tn,
           CASE WHEN to_regclass(format('%I.%I', s.schema_name, t.name)) IS NULL THEN '-'
                ELSE (xpath('/row/c/text()', query_to_xml(
                       format('SELECT count(*) AS c FROM %I.%I', s.schema_name, t.name), false, true, '')))[1]::text
           END AS v
    FROM s CROSS JOIN (VALUES ('events'), ('events_archive'), ('ledger_entry'), ('ledger_leg'), ('ledger_balance')) AS t(name)
  ),
  mods AS (
    SELECT s.schema_name AS sn,
           CASE WHEN to_regclass(format('%I.tenant_modules', s.schema_name)) IS NULL THEN '-'
                ELSE (xpath('/row/c/text()', query_to_xml(
                       format('SELECT coalesce(md5(string_agg(module_id || '':'' || version, '','' ORDER BY module_id, version)), ''-'') AS c FROM %I.tenant_modules',
                              s.schema_name), false, true, '')))[1]::text
           END AS v
    FROM s
  ),
  replay_q AS (
    SELECT s.schema_name AS sn,
           to_regclass(format('%I.ledger_leg', s.schema_name)) IS NOT NULL
             AND to_regclass(format('%I.ledger_balance', s.schema_name)) IS NOT NULL AS has_ledger,
           format('SELECT coalesce(g.ledger_id, b.ledger_id) AS ledger_id, coalesce(g.unit_ref, b.unit_ref) AS unit_ref, '
                  || 'coalesce(g.l, 0) AS l, coalesce(b.b, 0) AS b '
                  || 'FROM (SELECT ledger_id, unit_ref, sum(quantity) AS l FROM %1$I.ledger_leg GROUP BY 1, 2) g '
                  || 'FULL JOIN (SELECT ledger_id, unit_ref, sum(on_hand) AS b FROM %1$I.ledger_balance GROUP BY 1, 2) b '
                  || 'ON g.ledger_id = b.ledger_id AND g.unit_ref = b.unit_ref', s.schema_name) AS q
    FROM s
  ),
  replay AS (
    SELECT sn,
           CASE WHEN NOT has_ledger THEN '-' ELSE (xpath('/row/c/text()', query_to_xml(
                'SELECT coalesce(md5(string_agg(format(''%s|%s|%s|%s'', ledger_id, unit_ref, l, b), '';'' ORDER BY ledger_id COLLATE "C", unit_ref COLLATE "C")), ''-'') AS c FROM ('
                || q || ') x', false, true, '')))[1]::text END AS md5v,
           CASE WHEN NOT has_ledger THEN '-' ELSE (xpath('/row/c/text()', query_to_xml(
                'SELECT count(*) AS c FROM (' || q || ') x', false, true, '')))[1]::text END AS pairs,
           CASE WHEN NOT has_ledger THEN '-' ELSE (xpath('/row/c/text()', query_to_xml(
                'SELECT count(*) AS c FROM (' || q || ') x WHERE l <> b', false, true, '')))[1]::text END AS diff
    FROM replay_q
  )
  SELECT line FROM (
    SELECT 'public.tenants=' || (SELECT count(*) FROM public.tenants) AS line WHERE $1::text IN ('', 'public')
    UNION ALL SELECT 'public.tenant_schemas=' || (SELECT count(*) FROM public.tenant_schemas) WHERE $1::text IN ('', 'public')
    UNION ALL SELECT sn || '.' || tn || '=' || v FROM counted
    UNION ALL SELECT sn || '.modules=' || v FROM mods
    UNION ALL SELECT sn || '.ledger_replay=' || md5v FROM replay
    UNION ALL SELECT sn || '.ledger_pairs=' || pairs FROM replay
    UNION ALL SELECT sn || '.ledger_replay_diff=' || diff FROM replay
  ) m
  ORDER BY line COLLATE "C"
  """

  # The tables of the schema (ordinary and partitioned), the number infra's restore
  # design compares with the dump's table list (C1). `pg_class` is read with a bind
  # parameter (INV-7).
  @table_count_sql """
  SELECT count(*) FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = $1 AND c.relkind IN ('r', 'p')
  """

  @type summary :: %{
          required(:schema_name) => String.t(),
          required(:manifest_lines) => [String.t()],
          required(:table_count) => non_neg_integer(),
          required(:migration_version) => non_neg_integer(),
          required(:mismatches) => [String.t()]
        }

  @doc """
  The manifest statement: the statement of `scripts/backup/manifest.sql` with psql's
  `:'only'` variable replaced by a bind parameter. Public so that the drift guard can
  compare it with the FILE's own statement (see the moduledoc).
  """
  @spec manifest_sql() :: String.t()
  def manifest_sql, do: @manifest_sql

  @doc """
  Checks ONE schema. `opts[:manifest]` is the expected manifest: a list of `key=value`
  lines (the set's `manifest.txt` lines of that schema) or a map of `key => value`.
  Without it the check only reports; with it, the keys that differ are in
  `summary.mismatches`.
  """
  @spec run(term(), keyword()) :: {:ok, summary()} | {:error, atom()}
  def run(schema_name, opts \\ []) do
    case registered_schema(schema_name) do
      nil -> {:error, :not_in_registry}
      registration -> check(registration, opts)
    end
  rescue
    # every query of the check, the registry read first: a token, never the exception
    _exception -> {:error, :schema_unreadable}
  end

  @doc """
  The report lines: the manifest lines of the schema, then the two facts the manifest
  does not carry. The `check.` prefix keeps them apart from the manifest's own
  `<schema>.*` lines, so a caller can take the manifest lines with `grep "^<schema>\\."`.
  """
  @spec format_lines(summary()) :: [String.t()]
  def format_lines(summary) do
    summary.manifest_lines ++
      [
        "check.table_count=#{summary.table_count}",
        "check.migration_version=#{summary.migration_version}"
      ]
  end

  defp registered_schema(schema_name) when is_binary(schema_name) do
    Repo.get_by(Registration, schema_name: schema_name)
  end

  defp registered_schema(_schema_name), do: nil

  defp check(%Registration{schema_name: schema_name}, opts) do
    manifest_lines = manifest_lines(schema_name)

    summary = %{
      schema_name: schema_name,
      manifest_lines: manifest_lines,
      table_count: table_count(schema_name),
      migration_version: TenantProvisioning.tenant_migration_version(schema_name),
      mismatches: mismatches(manifest_lines, opts[:manifest])
    }

    {:ok, summary}
  end

  defp manifest_lines(schema_name) do
    %{rows: rows} = Repo.query!(@manifest_sql, [schema_name])
    Enum.map(rows, fn [line] -> line end)
  end

  defp table_count(schema_name) do
    %{rows: [[count]]} = Repo.query!(@table_count_sql, [schema_name])
    count
  end

  # The expected manifest may arrive as the set's `key=value` lines or as a map; both
  # are reduced to `key => value` before the comparison.
  defp mismatches(_lines, nil), do: []

  defp mismatches(lines, manifest) when is_list(manifest) or is_map(manifest) do
    expected = manifest_map(manifest)
    computed = Map.new(lines, &split_line/1)

    missing = Map.keys(expected) -- Map.keys(computed)
    unexpected = Map.keys(computed) -- Map.keys(expected)

    differing =
      Enum.filter(Map.keys(expected), fn key ->
        Map.has_key?(computed, key) and Map.get(computed, key) != Map.get(expected, key)
      end)

    Enum.sort(Enum.uniq(missing ++ unexpected ++ differing))
  end

  defp manifest_map(manifest) when is_map(manifest), do: manifest

  defp manifest_map(manifest) when is_list(manifest), do: Map.new(manifest, &split_line/1)

  defp split_line(line) do
    case String.split(line, "=", parts: 2) do
      [key, value] -> {key, value}
      [key] -> {key, ""}
    end
  end
end

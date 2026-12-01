defmodule Letflow.Release.CachedPlans do
  @moduledoc """
  T-3442 (P4 of the one-tenant restore) -- `Letflow.Release.drop_cached_plans/1`.

  The R6 probe (`test/letflow/release/cached_plans_test.exs`): a session BETWEEN
  transactions needs no help, but one in an OPEN TRANSACTION that used a table of the
  tenant can write ASIDE after a rename. So exactly the sessions holding a lock on a
  relation of this tenant's aside schemas (`aside_<date>_<schema>`,
  `failed_<time>_<schema>`) are ended; the pool reconnects by itself. Only the connected
  role's sessions are ended, another role's is reported as remaining. What COMMITTED
  before the call stays aside (`docs/runbooks/backup-restore.md`).

  The schema name is confirmed by the registry first, the platform tenant is refused,
  statements are literals with bound parameters (INV-1, INV-6, INV-7), output is counts
  and tokens (INV-4).
  """

  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @terminate_wait_ms 5_000

  @type summary :: %{
          schema_name: String.t(),
          aside_schemas: non_neg_integer(),
          terminated: non_neg_integer(),
          remaining: non_neg_integer()
        }

  @doc "Ends the stale sessions of one tenant. `:stale_sessions_remain`: do not resume."
  @spec run(term()) ::
          {:ok, summary()}
          | {:error,
             :not_in_registry
             | :platform_tenant_protected
             | :termination_failed
             | {:stale_sessions_remain, summary()}}
  def run(schema_name) do
    with {:ok, %{schema_name: name}} <- TenantProvisioning.operator_registration(schema_name) do
      asides = aside_schemas(name)
      terminated = Enum.count(holders(asides), fn [pid, own?] -> own? and terminate(pid) end)

      summary = %{
        schema_name: name,
        aside_schemas: length(asides),
        terminated: terminated,
        remaining: length(holders(asides))
      }

      if summary.remaining == 0,
        do: {:ok, summary},
        else: {:error, {:stale_sessions_remain, summary}}
    end
  rescue
    _error in [DBConnection.ConnectionError, Postgrex.Error] -> {:error, :termination_failed}
  end

  # The name is the registry's own (`tenant_<32 hex>`), so it is safe inside the pattern.
  defp aside_schemas(schema_name) do
    %{rows: rows} =
      Repo.query!(
        """
        SELECT nspname::text FROM pg_namespace
        WHERE nspname ~ ('^(aside|failed)_[0-9][0-9TtZz]*_' || $1::text || '$')
        """,
        [schema_name]
      )

    List.flatten(rows)
  end

  # `[pid, own role?]` per session locking an aside relation. A role that is no superuser sees
  # another role's `backend_type` as NULL, so NULL with a user name counts (autovacuum has none).
  defp holders(asides) do
    %{rows: rows} =
      Repo.query!(
        """
        SELECT DISTINCT a.pid, a.usename = current_user
        FROM pg_locks l
        JOIN pg_class c ON c.oid = l.relation
        JOIN pg_namespace n ON n.oid = c.relnamespace
        JOIN pg_stat_activity a ON a.pid = l.pid
        WHERE l.locktype = 'relation' AND l.granted
          AND l.database = (SELECT oid FROM pg_database WHERE datname = current_database())
          AND n.nspname = ANY($1::text[]) AND a.pid <> pg_backend_pid()
          AND (a.backend_type = 'client backend'
               OR (a.backend_type IS NULL AND a.usename IS NOT NULL))
        """,
        [asides]
      )

    rows
  end

  defp terminate(pid) do
    %{rows: [[gone?]]} =
      Repo.query!("SELECT pg_terminate_backend($1::int, $2::bigint)", [pid, @terminate_wait_ms])

    gone?
  end
end

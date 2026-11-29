defmodule Letflow.Oidc.InfrastructureFailure do
  @moduledoc """
  T-3204: tells an infrastructure failure (the database is restarting or unreachable, a pool
  is exhausted, a helper process does not answer) apart from every other error.

  The authentication path uses it so that "we cannot check this credential right now" is a
  retryable 503 and never "the credential is invalid" (401), which signs a web user out.
  Anything this module does not name keeps its old handling: a bad token stays 401, a
  programming error or a missing table stays a 500.
  """

  # SQLSTATE condition names (as `Postgrex.Error` carries them) of classes 08 (connection),
  # 53 (insufficient resources), 57 (operator intervention: shutdown, recovery) and 58
  # (system error), plus 25006: a write that reached a standby during a failover.
  @postgres_codes [
    :connection_exception,
    :connection_does_not_exist,
    :connection_failure,
    :sqlclient_unable_to_establish_sqlconnection,
    :sqlserver_rejected_establishment_of_sqlconnection,
    :transaction_resolution_unknown,
    :insufficient_resources,
    :disk_full,
    :out_of_memory,
    :too_many_connections,
    :configuration_limit_exceeded,
    :operator_intervention,
    :query_canceled,
    :admin_shutdown,
    :crash_shutdown,
    :cannot_connect_now,
    :idle_session_timeout,
    :system_error,
    :io_error,
    :read_only_sql_transaction
  ]

  # Modules whose `call` exit means "the process behind this call did not answer".
  @call_modules [GenServer, :gen_server, DBConnection.Holder]

  @doc "Is this exception an infrastructure failure?"
  @spec exception?(term()) :: boolean()
  def exception?(%DBConnection.ConnectionError{}), do: true
  def exception?(%Postgrex.Error{postgres: %{code: code}}), do: code in @postgres_codes
  def exception?(_other), do: false

  @doc """
  Is this exit reason an infrastructure failure? True for the exit of a call into a process
  that is gone or too slow, and for an infrastructure exception that took a process down.
  """
  @spec exit?(term()) :: boolean()
  def exit?({_reason, {module, :call, _args}}) when module in @call_modules, do: true
  def exit?({_reason, {DBConnection.Holder, :checkout, _args}}), do: true
  def exit?({%{__exception__: true} = exception, _stack}), do: exception?(exception)
  def exit?(_other), do: false
end

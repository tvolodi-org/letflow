defmodule Letflow.Oidc.InfrastructureFailureTest do
  @moduledoc "T-3204: which errors are an infrastructure failure (a retryable 503)."

  use ExUnit.Case, async: true

  alias Letflow.Oidc.InfrastructureFailure, as: Failure

  defp pg(code), do: %Postgrex.Error{postgres: %{code: code}}

  test "connection errors and shutdown/recovery/resource SQLSTATEs are infrastructure" do
    assert Failure.exception?(%DBConnection.ConnectionError{message: "closed"})

    for code <- [
          :cannot_connect_now,
          :admin_shutdown,
          :crash_shutdown,
          :connection_failure,
          :too_many_connections,
          :out_of_memory,
          :read_only_sql_transaction
        ] do
      assert Failure.exception?(pg(code)), inspect(code)
    end
  end

  test "statement errors and other exceptions are not" do
    for code <- [:unique_violation, :undefined_table, :insufficient_privilege] do
      refute Failure.exception?(pg(code)), inspect(code)
    end

    refute Failure.exception?(%Postgrex.Error{postgres: nil, message: "x"})
    refute Failure.exception?(%RuntimeError{message: "x"})
    refute Failure.exception?(%ArgumentError{message: "x"})
  end

  test "exits of a call that got no answer are infrastructure; other exits are not" do
    assert Failure.exit?({:timeout, {GenServer, :call, [self(), :x, 5000]}})
    assert Failure.exit?({:noproc, {:gen_server, :call, [self(), :x]}})
    assert Failure.exit?({:noproc, {DBConnection.Holder, :checkout, []}})
    assert Failure.exit?({%DBConnection.ConnectionError{message: "closed"}, []})

    refute Failure.exit?({%RuntimeError{message: "x"}, []})
    refute Failure.exit?(:normal)
    refute Failure.exit?({:badarg, []})
  end
end

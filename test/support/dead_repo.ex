defmodule Letflow.Test.DeadRepo do
  @moduledoc """
  A faked database outage (T-3204): a second `Letflow.Repo` instance that points at a port
  nothing listens on, installed as the CALLING process's dynamic repo. Every query this
  process then runs raises the real `DBConnection.ConnectionError` an outage raises; other
  processes and the Sandbox are untouched.
  """

  @doc "Runs `fun` while every `Letflow.Repo` query of this process fails to connect."
  @spec with_outage((-> result)) :: result when result: var
  def with_outage(fun) when is_function(fun, 0) do
    {:ok, pid} =
      Letflow.Repo.start_link(
        name: nil,
        hostname: "127.0.0.1",
        port: 1,
        pool: DBConnection.ConnectionPool,
        pool_size: 1,
        queue_target: 20,
        queue_interval: 20,
        log: false
      )

    previous = Letflow.Repo.put_dynamic_repo(pid)

    try do
      fun.()
    after
      Letflow.Repo.put_dynamic_repo(previous)
      Supervisor.stop(pid)
    end
  end
end

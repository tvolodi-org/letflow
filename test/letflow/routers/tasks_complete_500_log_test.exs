defmodule Letflow.Routers.TasksComplete500LogTest do
  @moduledoc """
  T-4271: every 500 of `POST /tasks/:id/complete` (the catch-all and the entity-write clause)
  writes one `task_complete_500` line with the trace id, the failing step and the closed reason
  tag, and never a value of the request.
  """
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias Letflow.Routers.Tasks

  @trace "488a48e5-1ccc-42a6-ba78-57d05458fb3a"
  @secret "secret@example.com"

  defp conn, do: Plug.Test.conn(:post, "/x") |> Plug.Conn.assign(:trace_id, @trace)

  defp line(reason, step) do
    capture_log(fn -> Tasks.log_complete_500(conn(), reason, step) end)
  end

  test "transition_failed logs tag, node id and the platform_call code" do
    log = line({:transition_failed, {:platform_call_x, "n_tenant", @secret}}, nil)
    assert log =~ "task_complete_500 trace=#{@trace} step=n_tenant reason=transition_failed"
    refute log =~ @secret

    log =
      line(
        {:transition_failed, {:node_type_not_yet_implemented, :x, "n7"}},
        nil
      )

    assert log =~ "step=n7 reason=transition_failed"

    log = line({:transition_failed, {:step_failed, "n1", :platform_call_refused}}, nil)
    assert log =~ "code=platform_call_refused"
  end

  test "entity_write_failed logs the step atom" do
    log = line({:entity_write_failed, 0, :insert}, :insert)
    assert log =~ "trace=#{@trace} step=insert reason=entity_write_failed"
  end

  test "other tags log the tag only, never values" do
    log = line({:graph_structure_invalid, %{email: @secret}}, nil)
    assert log =~ "step=- reason=graph_structure_invalid"
    refute log =~ @secret
    assert line(:instance_not_found, nil) =~ "reason=instance_not_found"
    assert line({:error, @secret}, nil) =~ "reason=error"
    refute line({:error, @secret}, nil) =~ @secret
  end

  test "T-4296 an unresolved platform step logs its node and its closed reason atom" do
    log = line({:platform_call_unresolved, "n_validate", :platform_step_arm_failed}, nil)

    assert log =~
             "step=n_validate reason=platform_call_unresolved code=platform_step_arm_failed"
  end
end

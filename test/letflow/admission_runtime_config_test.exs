defmodule Letflow.AdmissionRuntimeConfigTest do
  @moduledoc """
  Tests for ISS-0908 (GH-2032) -- `config/runtime.exs`'s prod-only `Letflow.Repo`
  `pool_size` default and the `:letflow, :admission, :reserved_headroom` wiring, per
  `lib/letflow/design/iss0908-admission-pool-headroom.md` §5/AC5.

  ## In-process evaluation, no subprocess

  The real `config/runtime.exs` is read with `env: :prod` through
  `Letflow.Test.RuntimeConfigEval` (the pattern of GH #2609 / #2611), and the assertions
  are on the resolved config: no node boot, no Repo, no database.

  Until T-5844 each case spawned a `MIX_ENV=prod mix run --no-start` child, after a
  `setup_all` that compiled `_build/prod`. A cold compile on a loaded CI runner outlasted
  the runner's per-file stall limit (`TEST_PARALLEL_FILE_TIMEOUT_S`) without one test
  finishing, so the partition was killed and main went red.

  `async: false`: the OS environment `runtime.exs` reads is global to the VM.
  """

  use ExUnit.Case, async: false

  alias Letflow.Test.RuntimeConfigEval, as: R

  setup do
    R.isolate_env()
  end

  @dummy_database_url "ecto://letflow:unused@localhost/letflow_unreachable"

  # -> {:ok, {pool_size, reserved_headroom}} | {:raised, message, formatted}
  defp run_runtime_config(extra_env) do
    vars =
      R.valid_base()
      |> Map.put("DATABASE_URL", @dummy_database_url)
      |> Map.merge(Map.new(extra_env))

    case R.evaluate(vars, :prod) do
      {{:ok, runtime}, _stderr} ->
        letflow = R.merged(runtime, :prod)[:letflow]
        {:ok, {letflow[Letflow.Repo][:pool_size], letflow[:admission][:reserved_headroom]}}

      {raised, _stderr} ->
        raised
    end
  end

  test "POOL_SIZE absent resolves pool_size to 30 (not the old default of 10)" do
    assert {:ok, {30, 2}} = run_runtime_config([])
  end

  test "POOL_SIZE explicitly set still overrides the new default" do
    assert {:ok, {15, 2}} = run_runtime_config([{"POOL_SIZE", "15"}])
  end

  test "RESERVED_HEADROOM absent resolves reserved_headroom to 2, matching Letflow.Admission's @default_reserved_headroom" do
    assert {:ok, {30, 2}} = run_runtime_config([])
  end

  test "RESERVED_HEADROOM explicitly set resolves end to end to the overridden value" do
    assert {:ok, {30, 5}} = run_runtime_config([{"RESERVED_HEADROOM", "5"}])
  end

  test "RESERVED_HEADROOM set to a non-numeric value fails fast the same way POOL_SIZE's own String.to_integer/1 line always has" do
    assert {:raised, _message, formatted} =
             run_runtime_config([{"RESERVED_HEADROOM", "abc"}])

    assert formatted =~ "ArgumentError"
  end
end

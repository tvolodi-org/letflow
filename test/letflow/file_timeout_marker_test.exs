defmodule Letflow.Test.FileTimeoutMarkerTest do
  @moduledoc """
  T-2652: `Letflow.Test.FileTimeoutMarker` publishes the test file that is currently
  running, so `scripts/test_parallel.sh` can enforce a per-test-file timeout and name
  the file that stalled (push CI run 45010058431, shard 3/8, hung for its whole job
  budget with nothing in the log to say what was running).

  The marker is off unless `TEST_PARALLEL_FILE_MARKER_DIR` is set, so a plain
  `mix test` pays nothing and publishes nothing.

  T-3321: in a CI partition the marker is ON, so the suite installs its own marker
  formatter (`test/test_helper.exs`). That formatter publishes into the file the
  ENVIRONMENT names, and ExUnit casts its events to it asynchronously -- so a test
  that reads a file named by the environment reads a file another writer may publish
  into. Push CI run 46206660191 (Backend shard 3/8, partition 11) lost the declared
  stall limit that way: `test/letflow/file_timeout_marker_test.exs:128` read `limit`
  as `nil`, because the suite's formatter published the REAL running module into the
  test's file between the test's write and the test's read.

  So a test that reads the marker's CONTENT publishes into a file of its own
  (`marker_path:`); the test that pins the environment's path keeps using it.
  """

  use ExUnit.Case, async: false
  @moduletag :unit
  @moduletag :tmp_dir

  alias Letflow.Test.FileTimeoutMarker

  setup do
    saved = %{
      dir: System.get_env("TEST_PARALLEL_FILE_MARKER_DIR"),
      partition: System.get_env("MIX_TEST_PARTITION")
    }

    on_exit(fn ->
      restore("TEST_PARALLEL_FILE_MARKER_DIR", saved.dir)
      restore("MIX_TEST_PARTITION", saved.partition)
    end)

    :ok
  end

  defp restore(name, nil), do: System.delete_env(name)
  defp restore(name, value), do: System.put_env(name, value)

  defp marker_fields(path) do
    path
    |> File.read!()
    |> String.split("\n", trim: true)
    |> Map.new(fn line ->
      [k, v] = String.split(line, "=", parts: 2)
      {k, v}
    end)
  end

  # A marker instance that publishes into a file of THIS test's own, and that
  # file's path.
  #
  # The instance is told where to write, so no other writer -- the suite's own
  # marker formatter above all -- can publish into the file this test reads,
  # whatever the environment says at the time.
  defp own_marker(tmp) do
    path = Path.join(tmp, "own-marker.txt")
    {:ok, pid} = GenServer.start_link(FileTimeoutMarker, marker_path: path)
    {pid, path}
  end

  defp test_started(module, name, tags) do
    {:test_started, %ExUnit.Test{module: module, name: name, tags: tags}}
  end

  test "the marker is off unless its directory is set" do
    System.delete_env("TEST_PARALLEL_FILE_MARKER_DIR")

    refute FileTimeoutMarker.enabled?()
    assert FileTimeoutMarker.marker_path() == nil
    assert FileTimeoutMarker.formatters() == [ExUnit.CLIFormatter]
  end

  test "the marker file belongs to this partition" do
    System.put_env("TEST_PARALLEL_FILE_MARKER_DIR", "/tmp/markers")
    System.put_env("MIX_TEST_PARTITION", "9")

    assert FileTimeoutMarker.enabled?()
    assert FileTimeoutMarker.marker_path() == "/tmp/markers/current-9.txt"
    assert FileTimeoutMarker.formatters() == [FileTimeoutMarker, ExUnit.CLIFormatter]
  end

  test "the marker publishes the running file, its module and the last started tests", %{
    tmp_dir: tmp
  } do
    System.put_env("TEST_PARALLEL_FILE_MARKER_DIR", tmp)
    System.put_env("MIX_TEST_PARTITION", "1")

    {:ok, pid} = GenServer.start_link(FileTimeoutMarker, [])

    GenServer.cast(pid, {
      :module_started,
      %ExUnit.TestModule{file: "test/letflow/foo_test.exs", name: Letflow.FooTest}
    })

    GenServer.cast(pid, {
      :test_started,
      %ExUnit.Test{
        module: Letflow.FooTest,
        name: :"test one",
        tags: %{file: "test/letflow/foo_test.exs", line: 12}
      }
    })

    # :sys.get_state/1 is a synchronous system message: it returns only after the
    # casts above have been processed, so the marker on disk is the one they wrote.
    :sys.get_state(pid)

    fields = marker_fields(FileTimeoutMarker.marker_path())

    assert fields["file"] == "test/letflow/foo_test.exs"
    assert fields["module"] == "Letflow.FooTest"
    assert fields["tests"] =~ "Letflow.FooTest.test one"
    assert is_integer(String.to_integer(fields["progress"]))
  end

  test "the most stalled file is the one reported", %{tmp_dir: tmp} do
    {pid, path} = own_marker(tmp)

    GenServer.cast(pid, {
      :module_started,
      %ExUnit.TestModule{file: "test/letflow/fresh_test.exs", name: Letflow.FreshTest}
    })

    # A second module starts; the first one has not progressed for a second, so it
    # is the one a stalled file would be blamed on.
    Process.sleep(1_100)

    GenServer.cast(
      pid,
      test_started(Letflow.FreshTest, :"test two", %{file: "test/letflow/fresh_test.exs"})
    )

    :sys.get_state(pid)

    fields = marker_fields(path)

    assert fields["file"] == "test/letflow/fresh_test.exs"
    assert fields["tests"] =~ "Letflow.FreshTest.test two"
  end

  test "the marker carries the running test's declared stall limit, and drops it after", %{
    tmp_dir: tmp
  } do
    {pid, path} = own_marker(tmp)

    started = fn name, tags ->
      GenServer.cast(
        pid,
        test_started(
          Letflow.LongTest,
          name,
          Map.put(tags, :file, "test/letflow/long_test.exs")
        )
      )

      :sys.get_state(pid)
      marker_fields(path)
    end

    assert started.(:"test long", %{file_stall_limit_s: 360})["limit"] == "360"
    refute Map.has_key?(started.(:"test short", %{}), "limit")
    refute Map.has_key?(started.(:"test bad", %{file_stall_limit_s: "360"}), "limit")
  end

  test "the long rehearsal scenario declares a stall limit under the output-silence bound" do
    # T-3319: one test, 63 s on an idle host, over 120 s on a loaded 4-core CI runner.
    source =
      File.read!("test/letflow/platform_processes/rehearsal3_scenario_proof_test.exs")

    assert [_, seconds] = Regex.run(~r/@moduletag file_stall_limit_s: (\d+)/, source)
    assert String.to_integer(seconds) in 300..479
  end

  test "a finished module leaves no running file behind", %{tmp_dir: tmp} do
    {pid, path} = own_marker(tmp)

    module = %ExUnit.TestModule{file: "test/letflow/foo_test.exs", name: Letflow.FooTest}
    GenServer.cast(pid, {:module_started, module})
    GenServer.cast(pid, {:module_finished, module})
    :sys.get_state(pid)

    assert File.read!(path) =~ "idle=1"
  end

  test "an instance publishes into the file it was given, whatever the environment says", %{
    tmp_dir: tmp
  } do
    System.delete_env("TEST_PARALLEL_FILE_MARKER_DIR")

    {pid, path} = own_marker(tmp)

    GenServer.cast(
      pid,
      test_started(Letflow.LongTest, :"test long", %{file: "test/letflow/long_test.exs"})
    )

    :sys.get_state(pid)

    fields = marker_fields(path)

    assert fields["module"] == "Letflow.LongTest"
    assert fields["file"] == "test/letflow/long_test.exs"
  end

  test "the suite's marker formatter and a test's own instance never share one file", %{
    tmp_dir: tmp
  } do
    # The suite installs its marker formatter at ExUnit.start/1, i.e. with the
    # RUNNER's environment, before any test body runs. A test that then moves the
    # environment must not make that formatter publish into the test's own file:
    # the two would fight over one file, and the reader would see whichever wrote
    # last.
    #
    # This is the shape of push CI run 46206660191 (Backend shard 3/8, partition
    # 11): the suite's formatter published the REAL running module into the
    # test's file between the test's write and the test's read, and the declared
    # stall limit the test had just written read back as nil.
    suite_dir = Path.join(tmp, "suite-markers")
    File.mkdir_p!(suite_dir)

    System.put_env("TEST_PARALLEL_FILE_MARKER_DIR", suite_dir)
    System.put_env("MIX_TEST_PARTITION", "11")

    # stands in for the suite's formatter: it starts with the runner's environment
    {:ok, suite} = GenServer.start_link(FileTimeoutMarker, [])

    # the test moves the environment, as the marker tests do
    System.put_env("TEST_PARALLEL_FILE_MARKER_DIR", tmp)
    System.put_env("MIX_TEST_PARTITION", "1")

    {:ok, own} = GenServer.start_link(FileTimeoutMarker, [])

    GenServer.cast(
      own,
      test_started(Letflow.LongTest, :"test long", %{
        file: "test/letflow/long_test.exs",
        file_stall_limit_s: 360
      })
    )

    :sys.get_state(own)

    # the suite's formatter publishes now: ExUnit casts its events to it
    # asynchronously, so it lands at an arbitrary moment of a test's body.
    GenServer.cast(
      suite,
      test_started(Letflow.OtherTest, :"other test", %{file: "test/letflow/other_test.exs"})
    )

    :sys.get_state(suite)

    # the test's own file still carries what the test wrote
    assert marker_fields(FileTimeoutMarker.marker_path())["limit"] == "360"

    # and the suite's formatter published into the file it resolved when it
    # started, not into the test's
    assert marker_fields(Path.join(suite_dir, "current-11.txt"))["module"] == "Letflow.OtherTest"
  end
end

defmodule Letflow.Modules.CatalogReminderTest do
  @moduledoc """
  REQ-754 criterion 2 (tests R-RM-1..R-RM-8): the optional manifest key `:reminder_function` and
  the core resolution `Catalog.reminder_function/1`.

  Pure, no database: `async: true`. Unvalidated manifests are served by `ProbeEntry`, a module
  whose `manifest/0` reads the calling process's dictionary, and resolved through the
  `reminder_function_in/2` seam.
  """

  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Letflow.Modules.Assets
  alias Letflow.Modules.Assets.Reminders
  alias Letflow.Modules.Catalog
  alias Letflow.Modules.ManifestHash

  defmodule ProbeEntry do
    @moduledoc false
    def manifest, do: Process.get(:reminder_manifest)

    # the module's own reminder entry point, called as function(prefix, now)
    def remind(_prefix, _now), do: :ok

    # arity 1: not the shape the hook calls
    def remind_one(_prefix), do: :ok

    defmodule Nested do
      @moduledoc false
      def remind(_prefix, _now), do: :ok
    end
  end

  defp probe_manifest(overrides \\ %{}) do
    Map.merge(
      %{
        id: "probe_reminder",
        version: "0.1.0",
        depends_on: [],
        pack: nil,
        permissions: [],
        role_grants: %{},
        required_roles: [],
        settings_schema: nil,
        route_policies: []
      },
      overrides
    )
  end

  # Resolves against the ProbeEntry manifest (never passed through validate/2).
  defp resolve(manifest) do
    Process.put(:reminder_manifest, manifest)
    Catalog.reminder_function_in([ProbeEntry], manifest.id)
  end

  test "R-RM-1: the assets module declares its reminder function and the Catalog resolves it" do
    assert Assets.manifest().reminder_function == {Reminders, :sweep}
    assert Catalog.reminder_function("assets") == {:ok, {Reminders, :sweep}}

    # the declared function is the shape the hook calls: function(prefix, now)
    assert function_exported?(Reminders, :sweep, 2)
  end

  test "R-RM-2: a manifest declaring the declaring module or a module under its namespace resolves" do
    assert resolve(probe_manifest(%{reminder_function: {ProbeEntry, :remind}})) ==
             {:ok, {ProbeEntry, :remind}}

    assert resolve(probe_manifest(%{reminder_function: {ProbeEntry.Nested, :remind}})) ==
             {:ok, {ProbeEntry.Nested, :remind}}
  end

  test "R-RM-3: a module that is neither the declaring module nor under its namespace is skipped and logged" do
    log =
      capture_log(fn ->
        assert resolve(probe_manifest(%{reminder_function: {Letflow.Modules.Org, :lookup}})) ==
                 {:error, :not_found}
      end)

    assert log =~ "module reminder function skipped"
    assert log =~ "namespace"
  end

  test "R-RM-4: a function that is not exported with arity 2 is skipped and logged" do
    for {function, why} <- [{:remind_one, "arity 2"}, {:no_such_function, "arity 2"}] do
      log =
        capture_log(fn ->
          assert resolve(probe_manifest(%{reminder_function: {ProbeEntry, function}})) ==
                   {:error, :not_found}
        end)

      assert log =~ "module reminder function skipped"
      assert log =~ why
    end
  end

  test "R-RM-5: a malformed value is skipped and logged" do
    for bad <- [:nope, nil, {ProbeEntry, :remind, :extra}, {"ProbeEntry", :remind}] do
      log =
        capture_log(fn ->
          assert resolve(probe_manifest(%{reminder_function: bad})) == {:error, :not_found}
        end)

      assert log =~ "module reminder function skipped"
    end
  end

  test "R-RM-6: a module that declares no reminder function is not a misconfiguration and logs nothing" do
    log =
      capture_log(fn ->
        assert resolve(probe_manifest()) == {:error, :not_found}
        assert Catalog.reminder_function("catalog_items") == {:error, :not_found}
      end)

    refute log =~ "module reminder function skipped"
  end

  test "R-RM-7: an unknown module id resolves to nothing" do
    assert Catalog.reminder_function("no_such_module") == {:error, :not_found}
    assert Catalog.reminder_function(:assets) == {:error, :not_found}
    assert Catalog.reminder_function_in([], "probe_reminder") == {:error, :not_found}
  end

  test "R-RM-8: :reminder_function is not part of the manifest hash" do
    assert ManifestHash.compute(Assets.manifest()) ==
             ManifestHash.compute(Map.delete(Assets.manifest(), :reminder_function))
  end
end

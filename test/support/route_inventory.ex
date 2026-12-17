defmodule Letflow.Support.RouteInventory do
  @moduledoc """
  Test support for the REQ-517 PR 2b route-scope walk (design
  `lib/letflow/design/req517-scoped-grants-admin-plane.md` section 4.1): discovers every
  route of every mounted core and module router and classifies it with
  `Letflow.Api.RouteScope.class_of/1`. The mount discovery is the one of
  `test/letflow/api/platform_scope_inventory_test.exs` (the `forward(...)` lines of
  `lib/letflow/plugs/api_pipeline.ex`, and the module routers of
  `Letflow.Modules.Catalog.entry_modules/0` mounted at `/modules/<manifest id>`).

  The committed snapshot of the default-sourced routes is a directory with one file per owner:
  `core.txt` for the core routers and `<manifest id>.txt` for the routes a module serves under
  `/modules/<manifest id>`. A new route of a module edits that module's file only. There is no
  total count: the walk compares the files with the real route table.
  """

  alias Letflow.Api.RouteScope
  alias Letflow.Modules.Catalog

  @pipeline_path "lib/letflow/plugs/api_pipeline.ex"
  @snapshot_dir "test/fixtures/route_scope/tenant_wide_default_routes"

  @doc "The directory of the committed default-route snapshot files."
  @spec snapshot_dir() :: Path.t()
  def snapshot_dir, do: @snapshot_dir

  @doc ~S(The owner of a snapshot line: `"core"`, or the manifest id of the module that serves it.)
  @spec snapshot_owner(String.t()) :: String.t()
  def snapshot_owner(line) do
    case String.split(line, [" ", "/"]) do
      [_method, "", "modules", id | _rest] when id != "" -> id
      _core -> "core"
    end
  end

  @doc "Every route of every mounted router, with its FULL mounted path and its class."
  @spec routes() :: [RouteScope.route_row()]
  def routes do
    mounts = Map.new(all_mounts())

    for router <- discovered_routers(),
        {method, local, key} <- router.__authz_routes__(),
        prefix = Map.fetch!(mounts, router) do
      declared = declared_class(router, method, local)

      private =
        if declared, do: %{policy_key: key, scope_class: declared}, else: %{policy_key: key}

      {class, source} = RouteScope.class_of(private)

      %{
        router: router,
        method: method,
        path: full_path(prefix, local),
        key: key,
        declared: declared,
        class: class,
        source: source
      }
    end
  end

  @doc "The sorted `METHOD FULL_PATH KEY` lines of the default-sourced routes (the snapshot)."
  @spec default_snapshot_lines([RouteScope.route_row()]) :: [String.t()]
  def default_snapshot_lines(routes) do
    routes
    |> Enum.filter(&(&1.source == :default))
    |> Enum.map(&RouteScope.snapshot_line/1)
    |> Enum.sort()
  end

  @doc "The committed snapshot, owner (file name without `.txt`) to its lines, as committed."
  @spec read_snapshot_files() :: %{String.t() => [String.t()]}
  def read_snapshot_files do
    for path <- Path.wildcard(Path.join(@snapshot_dir, "*.txt")), into: %{} do
      {Path.basename(path, ".txt"), read_lines(path)}
    end
  end

  @doc "The committed snapshot lines of all owners in one sorted list (blank lines ignored)."
  @spec read_snapshot() :: [String.t()]
  def read_snapshot do
    read_snapshot_files()
    |> Map.values()
    |> Enum.concat()
    |> Enum.sort()
  end

  @doc """
  What is wrong with the per-owner snapshot files, given the default-sourced lines of the route
  table: `[]` when every owner's file holds exactly its own lines, sorted. A line in another
  owner's file is reported twice, as `:missing` from its file and `:unexpected` in the other.
  """
  @spec snapshot_file_errors(%{String.t() => [String.t()]}, [String.t()]) ::
          [{:missing | :unexpected, String.t(), String.t()} | {:unsorted, String.t()}]
  def snapshot_file_errors(files, default_lines) do
    expected = Enum.group_by(default_lines, &snapshot_owner/1)
    owners = Enum.uniq(Enum.sort(Map.keys(files) ++ Map.keys(expected)))

    Enum.flat_map(owners, fn owner ->
      committed = Map.get(files, owner, [])
      wanted = Map.get(expected, owner, [])
      file = owner <> ".txt"
      sorted = Enum.sort(committed)

      Enum.map(wanted -- committed, &{:missing, file, &1}) ++
        Enum.map(committed -- wanted, &{:unexpected, file, &1}) ++
        if(committed == sorted, do: [], else: [{:unsorted, file}])
    end)
  end

  defp read_lines(path) do
    path
    |> File.read!()
    |> String.split(["\r\n", "\n"], trim: true)
  end

  defp declared_class(router, method, local) do
    Enum.find_value(router.__authz_route_scopes__(), fn
      {^method, ^local, class} -> class
      _other -> nil
    end)
  end

  defp pipeline_mounts do
    ~r/forward\(\s*"([^"]+)"\s*,\s*to:\s*([A-Za-z0-9_.]+)\s*\)/
    |> Regex.scan(File.read!(@pipeline_path))
    |> Enum.map(fn [_all, prefix, module] -> {Module.concat([module]), prefix} end)
  end

  defp module_mounts do
    for entry <- Catalog.entry_modules(),
        Code.ensure_loaded?(entry),
        function_exported?(entry, :router, 0) do
      {entry.router(), "/modules/" <> entry.manifest().id}
    end
  end

  defp all_mounts, do: pipeline_mounts() ++ module_mounts()

  defp discovered_routers do
    for module <- Application.spec(:letflow, :modules),
        Code.ensure_loaded?(module),
        function_exported?(module, :__authz_routes__, 0),
        do: module
  end

  defp full_path(prefix, "/"), do: prefix
  defp full_path(prefix, local), do: prefix <> local
end

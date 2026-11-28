defmodule Letflow.StockPackBumpFixture do
  @moduledoc """
  T-3287: makes the running test VM look like another BUILD of the `stock` module, so that a stock
  pack version bump can be played through the real tenant routes without shipping anything.

  A module's manifest is compiled into the build (`Letflow.Modules.Catalog`), so there is no runtime
  setting that changes it, and none is added for a test. `swap!/1` reloads
  `Letflow.Modules.Stock` with one function replaced, `manifest/0`, which then returns the compiled
  manifest merged with the given overrides (version, pack path, ...). Every other function is the
  compiled one. `restore!/0` loads the compiled beam again; the first `swap!/1` of a test registers
  it with `on_exit`. VM-global: callers MUST be `async: false`.

  A pack path of an override is relative to the application's `priv` directory like the real one;
  `pack_path!/1` writes a document under the system temp directory (never into `priv/`, which
  source scans read in parallel partitions) and returns such a path.
  """

  import ExUnit.Callbacks, only: [on_exit: 1]

  @module Letflow.Modules.Stock

  @doc "The manifest of the compiled build, also while a swap is loaded."
  def compiled_manifest do
    restore!()
    @module.manifest()
  end

  @doc "Reloads the stock entry module with `manifest/0` = compiled manifest merged with `overrides`."
  def swap!(overrides) when is_map(overrides) do
    manifest = Map.merge(compiled_manifest(), overrides)
    {@module, binary, _file} = :code.get_object_code(@module)

    {:ok, {@module, [debug_info: {:debug_info_v1, backend, data}]}} =
      :beam_lib.chunks(binary, [:debug_info])

    {:ok, forms} = backend.debug_info(:erlang_v1, @module, data, [])

    patched =
      Enum.map(forms, fn
        {:function, anno, :manifest, 0, _clauses} ->
          {:function, anno, :manifest, 0,
           [{:clause, anno, [], [], [:erl_parse.abstract(manifest)]}]}

        other ->
          other
      end)

    {:ok, @module, new_binary} = :compile.forms(patched, [:binary])

    unless Process.get(__MODULE__) do
      Process.put(__MODULE__, true)
      on_exit(&restore!/0)
    end

    load!(~c"t3287_stock_bump", new_binary)
    ^manifest = @module.manifest()
    :ok
  end

  @doc "Loads the compiled stock entry module again (idempotent)."
  def restore! do
    {@module, binary, file} = :code.get_object_code(@module)
    load!(file, binary)
  end

  defp load!(file, binary) do
    :code.purge(@module)
    {:module, @module} = :code.load_binary(@module, file, binary)
    :ok
  end

  @doc "Writes `document` as a pack file in the temp directory; returns its `manifest.pack` path."
  def pack_path!(document) do
    dir = Path.join(System.tmp_dir!(), "t3287-#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    file = Path.join(dir, "pack.json")
    File.write!(file, Jason.encode!(document))

    # `..` past the file system root stays at the root, so this reaches the absolute temp file
    # from wherever `priv` really is.
    String.duplicate("../", 32) <> String.trim_leading(file, "/")
  end

  @doc """
  The TEST-ONLY bump of a released pack document: pack version `0.2.1`, `stock_receipt` `1.0.1` =
  the released graph plus one harmless step, a human task `acknowledge` (no module write) between
  `post` and `end`. Never part of the shipped pack.
  """
  def test_only_bump(released) do
    definitions =
      Enum.map(released["definitions"], fn
        %{"process_key" => "stock_receipt"} = definition ->
          %{definition | "version" => "1.0.1", "graph" => add_step(definition["graph"])}

        other ->
          other
      end)

    %{released | "version" => "0.2.1", "definitions" => definitions}
  end

  defp add_step(%{"nodes" => nodes, "edges" => edges} = graph) do
    {to_end, rest} = Enum.split_with(edges, &(&1["target"] == "end"))
    [%{"source" => "post"} = last] = to_end

    node = %{
      "id" => "acknowledge",
      "node_type" => "HUMAN_TASK",
      "attributes" => %{"role" => "TENANT_ADMIN", "required_permission" => "StockApprove"}
    }

    %{
      graph
      | "nodes" => nodes ++ [node],
        "edges" =>
          rest ++
            [
              %{last | "target" => "acknowledge"},
              %{"id" => "e_ack", "source" => "acknowledge", "target" => "end"}
            ]
    }
  end
end

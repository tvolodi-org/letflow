defmodule Letflow.PlatformProcesses.DefinitionV6 do
  @moduledoc """
  The DOCUMENT of version "6" of `platform.register_tenant` (owner D-270, BP-PLATFORM-43): v5 with
  ONE new step, `derive_hostname`, between `validate` and `create`.

  The step (`tenant.derive_hostname`, `Letflow.PlatformFunctions.Impl.TenantDeriveHostname`) gives an
  EMPTY hostname the short name, a dot and the FIRST allowed suffix
  (`Letflow.TenantProvisioner.Config.allowed_hostname_suffixes/0`), after the same check a typed host
  gets (`Letflow.TenantProvisioner.Request.hostname/2`), and writes the effective value to the
  variable `hostname` (the step `record_onboarding` already reads it) and the flag
  `hostname_derived` (true when derived, false when typed or when no suffix is allowed). An explicit
  hostname and an empty suffix list change nothing. The rule is on the server, in the process, so the
  menu form and the API doors give the same result.

  ## Why a new version

  The node list and the descriptions are part of the graph and of its hash (see
  `Letflow.PlatformProcesses.DefinitionV5`), so v5 stays as shipped. `Letflow.PlatformProcesses.Seed`
  writes this document under the switch that wrote v5 (`LETFLOW_SEED_REGISTER_TENANT_V4` on) and the
  activation deprecates v5. An instance that started on v5 finishes on its snapshot: with an empty
  hostname its `record_onboarding` stays a no-op, as before.
  """

  alias Letflow.PlatformProcesses.DefinitionV2
  alias Letflow.PlatformProcesses.DefinitionV5

  @version "6"

  @description "Registers a new tenant (organisation): creates it and its database schema, records it, sets up its sign-in realm and first administrator, installs the default modules and sends the notice. An empty hostname becomes the short name, a dot and the first allowed hostname ending. It starts from the menu entry, where a form asks for the data, or from the API doors, which send the data with the start request."

  @derive_description "Gives an empty hostname its value: the short name, a dot and the first allowed hostname ending, checked like a typed one (a reserved or invalid short name is refused). A typed hostname is left as it is; with no allowed ending the hostname stays empty. Writes hostname and hostname_derived (true when derived)."

  @hostname_source "API door (start request) or the start form; empty: the derive_hostname step makes it from the short name and the first allowed ending"

  @spec name() :: String.t()
  def name, do: DefinitionV5.name()

  @spec version() :: String.t()
  def version, do: @version

  @spec description() :: String.t()
  def description, do: @description

  @spec start_permission() :: String.t()
  def start_permission, do: DefinitionV5.start_permission()

  @doc "The graph of v6: v5's graph with the `derive_hostname` step after `validate`. Pure."
  @spec graph() :: map()
  def graph do
    v5 = DefinitionV5.graph()

    derive =
      "derive_hostname"
      |> derive_node()
      |> put_in(["attributes", "description"], @derive_description)

    nodes =
      Enum.flat_map(v5["nodes"], fn
        %{"id" => "validate"} = node -> [node, derive]
        %{"id" => "start"} = node -> [retext_start(node)]
        node -> [node]
      end)

    edges =
      Enum.flat_map(v5["edges"], fn
        %{"id" => "e2", "source" => "validate", "target" => "create"} ->
          [
            DefinitionV2.edge("e2", "validate", "derive_hostname"),
            DefinitionV2.edge("e20", "derive_hostname", "create")
          ]

        edge ->
          [edge]
      end)

    %{v5 | "nodes" => nodes, "edges" => edges}
  end

  defp derive_node(id) do
    DefinitionV2.call_node(id, "tenant.derive_hostname", %{
      "slug" => %{"var" => "slug"},
      "hostname" => %{"var" => "hostname"}
    })
  end

  defp retext_start(node) do
    update_in(node, ["attributes", "start_inputs"], fn inputs ->
      Enum.map(inputs, fn
        %{"name" => "hostname"} = input -> %{input | "source" => @hostname_source}
        input -> input
      end)
    end)
  end

  @doc "The declared start inputs, as the START node of v6 carries them. Pure."
  @spec start_inputs() :: [map()]
  def start_inputs do
    graph()["nodes"]
    |> Enum.find(&(&1["id"] == "start"))
    |> get_in(["attributes", "start_inputs"])
  end

  @doc "v5's typed context plus `hostname_derived` (boolean), each variable with a description."
  @spec variable_schemas() :: [
          %{variable_key: String.t(), json_schema: map(), description: String.t()}
        ]
  def variable_schemas do
    DefinitionV5.variable_schemas()
    |> Enum.map(fn
      %{variable_key: "hostname"} = schema ->
        %{schema | description: "Optional start input. Comes from: #{@hostname_source}."}

      schema ->
        schema
    end)
    |> Kernel.++([
      %{
        variable_key: "hostname_derived",
        json_schema: %{"type" => "boolean"},
        description:
          "True when the derive_hostname step made the hostname from the short name; false for a typed hostname or when no ending is allowed. Written by the step; not a start input."
      }
    ])
  end

  @doc "The attributes of a definition of this document (no `created_by`)."
  @spec attrs() :: map()
  def attrs do
    %{
      name: name(),
      version: @version,
      description: @description,
      graph: graph(),
      start_permission: start_permission()
    }
  end
end

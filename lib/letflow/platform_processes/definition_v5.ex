defmodule Letflow.PlatformProcesses.DefinitionV5 do
  @moduledoc """
  The DOCUMENT of version "5" of `platform.register_tenant` (T-3448, owner review of the v4
  document): v4 with DESCRIPTIONS. It changes no behaviour: the same node ids, node types, edges,
  mappings, menu entry, start permission and variable types.

  What it adds:

    * a plain description of the process (the row's `description`);
    * `attributes.description` on EVERY node of the graph;
    * `attributes.start_inputs` on the START node: the variables a start may carry -- name, type,
      required, and where the value comes from -- so the designer's node panel shows them;
    * a `description` on every variable schema.

  ## Why a new version

  The node attributes are part of the graph, the graph hash is inside the signature of
  `activated_by` (`Letflow.Definitions.ActivatedBy`), and the seed answers `:version_taken` for a
  row of its own version that carries another graph. So v4 stays as shipped and this document is
  version "5": `Letflow.PlatformProcesses.Seed` writes it under the switch that wrote v4
  (`LETFLOW_SEED_REGISTER_TENANT_V4`: off writes v3, on writes the newest version). The activation
  deprecates v4; instances that run on it finish on their snapshot.

  `docs/bp/platform.json` (BP-PLATFORM-01, `definition`) carries these texts for the BP page; a
  test pins the two to each other.
  """

  alias Letflow.PlatformProcesses.DefinitionV4

  @version "5"

  @description "Registers a new tenant (organisation): creates it and its database schema, records it, sets up its sign-in realm and first administrator, installs the default modules and sends the notice. It starts from the menu entry, where a form asks for the data, or from the API doors, which send the data with the start request."

  @node_descriptions %{
    "start" =>
      "The process starts here with the start inputs listed below. The API doors (the operator route, the tenant provisioner, the self-service sign-up) send them in the start request; a menu click sends none, and an absent variable reads as null.",
    "form_gate" =>
      "Tests variables.slug != null: a start that brought a slug (an API door) goes straight to validation. A start without a slug (the menu entry) goes to the tenant data form first, which is shown only in this case.",
    "tenant_data" =>
      "The person who started the process (or a holder of PLATFORM_ADMIN) fills in the tenant data; slug and name are required. On completion the server derives notify_admin and provision_realm from the values.",
    "validate" =>
      "Checks, without writing anything, that the slug and the name are acceptable and that the slug is not reserved or taken by another tenant.",
    "create" => "Creates the tenant in the tenant registry and returns its id (tenant_id).",
    "provision" =>
      "Creates the tenant's database schema, runs its migrations and activates the tenant; returns the schema name (schema_name).",
    "record_lifecycle" =>
      "Writes the lifecycle record of the tenant: from the admission of a tenant that came from the provisioner or the sign-up, and for an operator-made tenant the operator row, which carries the marker of the default modules (T-4525).",
    "record_onboarding" =>
      "Records the tenant's hostname in its onboarding record; without a hostname it does nothing.",
    "realm_gate" =>
      "Tests variables.provision_realm == true: if no realm was given and there is an administrator to invite, the process makes the realm; otherwise it goes straight to binding.",
    "provision_realm" =>
      "Asks the tenant provisioner to make the sign-in realm and the first administrator, mails the invitation once and returns the realm id (realm_id).",
    "bind_realm" => "Binds the sign-in realm to the tenant; without a realm id it does nothing.",
    "grant_first_admins" =>
      "Stores the pending administrator grant for admin_email, which takes effect at that person's first sign-in; without an address it does nothing.",
    "install_default_modules" =>
      "Installs the platform's default modules (and what they depend on) into the new tenant.",
    "notify_gate" =>
      "Tests variables.notify_admin == true: the notice step runs only when it is true, otherwise the process ends at once.",
    "notify" => "Sends the tenant_registered notice to the administrator's e-mail address.",
    "end" => "The registration is complete and the instance ends."
  }

  # {name, required, source}: the start inputs, in the order of the start form, then the values
  # only the API doors and the server give. The type is read from the variable schemas.
  @start_inputs [
    {"slug", true,
     "API door (start request; the provisioner and the sign-up make it from the tenant id) or the start form"},
    {"name", true, "API door (start request) or the start form"},
    {"hostname", false, "API door (start request) or the start form"},
    {"realm_id", false,
     "API door (start request) or the start form; otherwise written by the provision_realm step"},
    {"admin_email", false, "API door (start request) or the start form"},
    {"tenant_type", false, "API door (operator route) or the start form"},
    {"language", false,
     "API door (provisioner or sign-up) or the start form; absent means English"},
    {"requested_tenant_id", false, "API door only (provisioner or sign-up)"},
    {"notify_admin", false,
     "derived by the server: set by the API door, or from the start form (true when an administrator address is given)"},
    {"provision_realm", false,
     "derived by the server: set by the API door, or from the start form (true when there is an administrator address and no realm)"}
  ]

  # The variables a step writes and no start carries.
  @step_outputs %{
    "tenant_id" => "The id of the new tenant, written by the create step; not a start input.",
    "schema_name" =>
      "The database schema of the new tenant, written by the provision step; not a start input."
  }

  @spec name() :: String.t()
  def name, do: DefinitionV4.name()

  @spec version() :: String.t()
  def version, do: @version

  @spec description() :: String.t()
  def description, do: @description

  @spec start_permission() :: String.t()
  def start_permission, do: DefinitionV4.start_permission()

  @doc "The declared start inputs, as the START node carries them. Pure."
  @spec start_inputs() :: [map()]
  def start_inputs do
    types =
      Map.new(DefinitionV4.variable_schemas(), &{&1.variable_key, &1.json_schema["type"]})

    Enum.map(@start_inputs, fn {name, required, source} ->
      %{
        "name" => name,
        "type" => Map.fetch!(types, name),
        "required" => required,
        "source" => source
      }
    end)
  end

  @doc "The graph of v5: v4's graph with a description on every node. Pure."
  @spec graph() :: map()
  def graph do
    Map.update!(DefinitionV4.graph(), "nodes", fn nodes -> Enum.map(nodes, &describe/1) end)
  end

  defp describe(%{"id" => id} = node) do
    added = %{"description" => Map.fetch!(@node_descriptions, id)}

    added =
      if id == "start", do: Map.put(added, "start_inputs", start_inputs()), else: added

    Map.update(node, "attributes", added, &Map.merge(&1, added))
  end

  @doc "v4's typed context, each variable with a description."
  @spec variable_schemas() :: [
          %{variable_key: String.t(), json_schema: map(), description: String.t()}
        ]
  def variable_schemas do
    inputs = Map.new(start_inputs(), &{&1["name"], &1})

    Enum.map(DefinitionV4.variable_schemas(), fn %{variable_key: key} = schema ->
      Map.put(schema, :description, variable_description(key, inputs))
    end)
  end

  defp variable_description(key, inputs) do
    case Map.fetch(inputs, key) do
      {:ok, input} ->
        need = if input["required"], do: "Required", else: "Optional"
        "#{need} start input. Comes from: #{input["source"]}."

      :error ->
        Map.fetch!(@step_outputs, key)
    end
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

defmodule Letflow.PlatformProcesses.DefinitionV4 do
  @moduledoc """
  The DOCUMENT of version "4" of `platform.register_tenant` (T-3301, START-5a; design record
  "process start and forms" of 2026-11-28, sections 6, 8 and 9): the menu entry starts the
  instance and its first screen is a task of it. It is v3's graph with the start edge replaced:

      start -> form_gate
      form_gate --[variables.slug != null]--> validate          (the API doors give the values)
      form_gate --(default)--> tenant_data -> validate          (a start with no variables)

  `tenant_data` is the start-form task (`start_form: true`), assigned to the starter
  (`assignee_type: "STARTER"`, or a holder of `PLATFORM_ADMIN`). Its values are start values of
  the platform calls by the 2026-11-29 amendment of decision 0094 (b), and completing it needs
  the calls' permissions (`Letflow.Engine.StartFormAuthority`). The variables are v3's.

  ## The two derived variables (T-3302)

  `notify_admin` and `provision_realm` are NOT fields the person fills in: they are DERIVED from
  the fields that are (design record section 9), by the SERVER, at the completion of the task
  (`Letflow.Engine.StartFormAuthority.derive_variables/4` ->
  `Letflow.PlatformProcesses.derive_start_form_variables/2`). A submitted value of either name
  is overwritten by the derived one, so the form path reaches the same gates as the API doors,
  which carry the same two values in their start variables
  (`Letflow.PlatformProcesses.operator_variables/3`).

  ## The menu entry (T-3302)

  The graph carries the `entry` attribute (`Letflow.Definitions.Entry`): the side menu entry of
  the process, in the three languages of the platform. It is a HINT of the menu only: who may
  start the process is decided by the start checks of `Letflow.Engine.create/2`, never by this
  attribute.

  NO LONGER SEEDED (T-3448): `Letflow.PlatformProcesses.DefinitionV5` (this document with
  descriptions) is what `Letflow.PlatformProcesses.Seed` writes with the host's switch
  `LETFLOW_SEED_REGISTER_TENANT_V4` on. This document stays as shipped: it is v5's base, and an
  environment that holds its row keeps it, deprecated, after v5 is switched on.
  """

  alias Letflow.PlatformProcesses.DefinitionV2
  alias Letflow.PlatformProcesses.DefinitionV3

  @version "4"
  @description "Register a tenant (v4): v3, with the tenant data entered in the first task of the process when the start gives none."

  # {variable, title, extra JSON-Schema keys}, in the order of the form.
  @fields [
    {"slug", "Slug", %{}},
    {"name", "Name", %{}},
    {"hostname", "Hostname", %{}},
    {"realm_id", "Realm ID (leave empty to have one made)", %{}},
    {"admin_email", "Administrator e-mail", %{"format" => "email"}},
    {"tenant_type", "Tenant type", %{"enum" => ["test", "production"]}},
    {"language", "Invitation language", %{"enum" => ["ru", "kk", "en"]}}
  ]

  # The menu entry of the process (T-3302): the three languages of the platform, the platform
  # menu group. `permission_hint` is a hint only (never read to decide anything).
  @entry %{
    "label" => %{
      "en" => "Register tenant",
      "ru" => "Регистрация организации",
      "kk" => "Ұйымды тіркеу"
    },
    "group" => "platform",
    "permission_hint" => "TenantsManage"
  }

  @spec name() :: String.t()
  def name, do: DefinitionV2.name()

  @spec version() :: String.t()
  def version, do: @version

  @spec description() :: String.t()
  def description, do: @description

  @spec start_permission() :: String.t()
  def start_permission, do: DefinitionV2.start_permission()

  @doc "The graph of v4. Pure."
  @spec graph() :: map()
  def graph do
    v3 = DefinitionV3.graph()

    edges =
      Enum.flat_map(v3["edges"], fn
        %{"source" => "start", "target" => first} ->
          [
            DefinitionV2.edge("e16", "start", "form_gate"),
            Map.put(
              DefinitionV2.edge("e17", "form_gate", first),
              "condition",
              "variables.slug != null"
            ),
            Map.put(
              DefinitionV2.edge("e18", "form_gate", "tenant_data"),
              "is_default",
              true
            ),
            DefinitionV2.edge("e19", "tenant_data", first)
          ]

        edge ->
          [edge]
      end)

    gate = %{"id" => "form_gate", "node_type" => "EXCLUSIVE_GATEWAY"}
    [start | steps] = v3["nodes"]

    %{"nodes" => [start, gate, tenant_data() | steps], "edges" => edges, "entry" => @entry}
  end

  defp tenant_data do
    keys = Enum.map(@fields, &elem(&1, 0))

    properties =
      Map.new(@fields, fn {key, title, extra} ->
        {key, Map.merge(%{"type" => "string", "title" => title}, extra)}
      end)

    %{
      "id" => "tenant_data",
      "node_type" => "HUMAN_TASK",
      "attributes" => %{
        "role" => "PLATFORM_ADMIN",
        "assignee_type" => "STARTER",
        "start_form" => true,
        "completer_inputs" => keys,
        "form_schema" => %{
          "type" => "object",
          "properties" => properties,
          "required" => ["slug", "name"]
        }
      }
    }
  end

  @spec variable_schemas() :: [%{variable_key: String.t(), json_schema: map()}]
  defdelegate variable_schemas(), to: DefinitionV3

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

defmodule Letflow.Modules.Hr do
  @moduledoc """
  Module `hr` (T-4404, HR slice H1 build task B1; design `docs/bp/hr/h1-module-shell.md` sections
  3.3, 4.1 and 7; owner decisions D-276 and D-277): the shell of the human resources module.

  Two entity types, `hr_employee_card` (the HR card of one org employee, `org_employee_id` a
  real unique foreign key onto `org_employee`) and `hr_company_signer` (one signer period of one
  legal entity), shipped by the pack `priv/modules/hr/pack.json` (generated from
  `priv/modules/hr/entity_definitions/` by `priv/modules/hr/generate_pack.exs`). The module
  depends on `org`. Both types are in `manages_entity_types`, so the generic write routes answer
  403 `entity_type_managed`.

  ## Restriction rows (design 3.3)

  `on_install/3` activates the two types and then writes one `entity_type_restrictions` row per
  HR type and **no** `user_entity_type_grants` row. A tenant administrator holds `EntitiesQuery`
  and would otherwise read HR data through the generic routes; with the restriction rows
  `Letflow.Entities.TypeAccess` hides the types from every generic read and from the record
  history, exactly as an unknown type. HR data is then read only through the HR routes that check
  `:HrAccess` (later build tasks B2 to B5). This is the normal permission model applied to a new
  type: no masking, encryption, reveal action, read log or field-level restriction (D-277,
  postponed by the owner). The insert is idempotent (`on_conflict: :nothing`).

  B1 ships no route and no new permission atom: `:HrAccess` already exists in core
  (T-4373). B2 (T-4405) adds the Chief HR Officer list (`Letflow.Api.HrOfficers`, a per-user
  list in the module's tenant row; the only source of `:HrAccess` for a user, read at the request
  edge by `Letflow.Plugs.Authorize`) and the two officers routes (`Letflow.Modules.Hr.Router`),
  guarded by the module permission `:HrOfficersManage` (tenant scope, so the tenant administrator holds it; it is not `:HrAccess`). The module version stays 0.1.0: no pack, type or setting
  schema changed.
  """

  @behaviour Letflow.Modules.Module

  import Letflow.Modules.Module, only: [defmanifest: 1]

  alias Letflow.Modules.EntityActivation
  alias Letflow.Repo

  # Must stay equal to `manages_entity_types` in the manifest below (defmanifest takes literals).
  @types ["hr_employee_card", "hr_company_signer"]

  @doc "The entity types of the module (also the types restricted at install)."
  @spec entity_types() :: [String.t()]
  def entity_types, do: @types

  @impl true
  defmanifest(
    id: "hr",
    version: "0.1.0",
    min_upgradable_from: "0.1.0",
    depends_on: ["org"],
    pack: "modules/hr/pack.json",
    permissions: [:HrOfficersManage],
    role_grants: %{},
    required_roles: [],
    settings_schema: nil,
    route_policies: [
      {"GET", "/officers", :HrOfficersManage},
      {"PUT", "/officers", :HrOfficersManage}
    ],
    manages_entity_types: ["hr_employee_card", "hr_company_signer"],
    scope_declarations: %{
      "hr_employee_card" => :tenant_wide,
      "hr_company_signer" => :tenant_wide
    },
    import_functions: []
  )

  @impl true
  def router, do: Letflow.Modules.Hr.Router

  @impl true
  def on_install(prefix, _settings, ctx) do
    with :ok <- EntityActivation.activate_and_promote(prefix, ctx, @types) do
      restrict_types(prefix)
    end
  end

  # One restriction row per HR type, no grant row (design 3.3).
  defp restrict_types(prefix) do
    now = DateTime.utc_now()

    entries =
      Enum.map(@types, fn type ->
        %{id: Ecto.UUID.bingenerate(), entity_type: type, inserted_at: now, updated_at: now}
      end)

    {_count, _} =
      Repo.insert_all("entity_type_restrictions", entries,
        on_conflict: :nothing,
        conflict_target: [:entity_type],
        prefix: prefix
      )

    :ok
  end
end

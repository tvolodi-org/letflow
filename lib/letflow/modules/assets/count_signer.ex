defmodule Letflow.Modules.Assets.CountSigner do
  @moduledoc """
  REQ-819 / GH #4372 (asset count slice K4, owner decision D-128, spec `docs/assets/asset-count.md`
  section 5): who may decide the lines of a count result and sign it.

  T-4880 (owner, 15 Dec: one way to do a thing across modules): WHO signs is decided by the platform approval
  route of the module `assets` (`Letflow.Approval.Routes`, saved by `PUT /approval-routes/assets`). Its FIRST stage
  names a role or one person; the caller must be that person or hold that role. A count is signed by one person,
  so a route of several stages or a `how_many` above 1 is read through its first stage only (the count carries no
  decision rows). No row is no route, and then today's rule stays: the tenant setting `count_signer_role`
  (default `accountant`, `Settings.count_signer_role/1`) names the role, so an existing tenant behaves as before
  without a data migration (the setting IS its default route). The self-approval audit is unchanged: `sign/3`
  stores `signer_id` and `signer_in_commission`.

  A role signer is a member of the group of a `tenant_role` row of kind `process_routing_role`.
  There is no fallback to another role and no administrator bypass: the roles of the token are never
  read. `Letflow.Tasks.resolve_principal_scope/2` lists the role names of every kind, so this module
  checks the kind itself: a `platform_role` row of the same name makes the role "not configured".
  Role names are unique per tenant schema, so a name is either a routing role or a platform role.
  The tenant is the `prefix` only (INV-1); every value is a bound parameter (INV-7).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Approval.Route
  alias Letflow.Identity.TenantRole
  alias Letflow.Modules.Assets.Settings
  alias Letflow.Repo
  alias Letflow.Tasks

  @module_id "assets"

  @doc "The role name that signs (the route's first stage, else the tenant setting); \"\" for a route that names a person."
  @spec role(String.t()) :: String.t()
  def role(prefix) when is_binary(prefix) do
    case signer(prefix) do
      {:role, name} -> name
      {:user, _id} -> ""
    end
  end

  # The route of the module wins; no route (or no readable stage) is the setting.
  defp signer(prefix) do
    case Repo.get_by(Route, [module_id: @module_id], prefix: prefix) do
      %Route{stages: [%{"who" => %{"role" => role}} | _]} when is_binary(role) -> {:role, role}
      %Route{stages: [%{"who" => %{"user_id" => id}} | _]} when is_binary(id) -> {:user, id}
      _none -> {:role, Settings.count_signer_role(prefix)}
    end
  end

  @doc "`%{\"name\", \"configured\", \"held\"}`: whether the role is set up and whether `user_id` holds it."
  @spec status(String.t(), term()) :: map()
  def status(prefix, user_id) when is_binary(prefix) do
    case signer(prefix) do
      {:user, id} ->
        %{"name" => "", "configured" => true, "held" => to_string(user_id) == id}

      {:role, name} ->
        configured = configured?(prefix, name)

        %{
          "name" => name,
          "configured" => configured,
          "held" => configured and held?(prefix, user_id, name)
        }
    end
  end

  @doc "`:ok`, `{:error, :signer_role_not_configured}` or `{:error, :signer_role_not_held}`."
  @spec check(String.t(), term()) ::
          :ok | {:error, :signer_role_not_configured | :signer_role_not_held}
  def check(prefix, user_id) when is_binary(prefix) do
    case status(prefix, user_id) do
      %{"configured" => false} -> {:error, :signer_role_not_configured}
      %{"held" => false} -> {:error, :signer_role_not_held}
      _ -> :ok
    end
  end

  defp configured?(prefix, name) do
    Repo.exists?(
      from(t in TenantRole, where: t.name == ^name and t.kind == :process_routing_role),
      prefix: prefix
    )
  end

  defp held?(prefix, user_id, name) when is_binary(user_id) do
    name in Tasks.resolve_principal_scope(user_id, prefix: prefix).role_names
  end

  defp held?(_prefix, _user_id, _name), do: false
end

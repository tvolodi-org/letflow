defmodule Letflow.Modules.Hr.Settings do
  @moduledoc """
  T-4442 (HR slice H7, build task H7-1; design `docs/bp/hr/h7-bonus-director-open-processes.md` D1):
  the module setting `unlinked_kinds`, the order kinds the employee card offers under "New
  document" (documents with no process, created from the card). Start value `["bonus"]`. A kind
  moves from "unlinked" to a process later by configuration, so the list is a setting and not a
  constant of the screen.

  `unlinked_kinds/1` reads the active install row of the tenant (`prefix` from the token only,
  INV-1). An unset, unreadable or invalid value reads as the default; kinds the registry
  (`Letflow.Modules.Hr.OrderKinds`) does not know are dropped, and `cancellation` never is offered
  (it is made by the cancel action). Own file: the entry file is scanned by the H4 purity scan.
  """

  alias Letflow.Modules.Hr.OrderKinds
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo

  @default ["bonus"]

  @doc "The default list."
  @spec default_unlinked_kinds() :: [String.t()]
  def default_unlinked_kinds, do: @default

  @doc "The unlinked kinds of the tenant, in the stored order, known kinds only."
  @spec unlinked_kinds(String.t()) :: [String.t()]
  def unlinked_kinds(prefix) when is_binary(prefix) do
    case Repo.get_by(TenantModule, [module_id: "hr", status: :active], prefix: prefix) do
      %TenantModule{settings: %{"unlinked_kinds" => kinds}} when is_list(kinds) ->
        kinds |> Enum.filter(&offered?/1) |> Enum.uniq()

      _ ->
        @default
    end
  rescue
    _ -> @default
  end

  @doc """
  Stores the list, keeping every other settings key (`hr_officers` lives in the same map). Only
  known, offerable kinds are accepted (`{:error, :invalid_kinds}`); `{:error, :not_installed}`
  when the module has no active row.
  """
  @spec put_unlinked_kinds(String.t(), term()) :: {:ok, [String.t()]} | {:error, term()}
  def put_unlinked_kinds(prefix, kinds) when is_binary(prefix) do
    with true <- is_list(kinds) and Enum.all?(kinds, &(is_binary(&1) and offered?(&1))),
         %TenantModule{} = row <-
           Repo.get_by(TenantModule, [module_id: "hr", status: :active], prefix: prefix) do
      kinds = Enum.uniq(kinds)

      row
      |> TenantModule.settings_changeset(%{
        settings: Map.put(row.settings || %{}, "unlinked_kinds", kinds)
      })
      |> Repo.update(prefix: prefix)
      |> case do
        {:ok, _} -> {:ok, kinds}
        {:error, _} = err -> err
      end
    else
      false -> {:error, :invalid_kinds}
      nil -> {:error, :not_installed}
    end
  end

  defp offered?(kind), do: kind != "cancellation" and OrderKinds.known?(kind)
end

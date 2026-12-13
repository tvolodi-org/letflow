defmodule Letflow.Api.HrOfficers do
  @moduledoc """
  T-4405 (HR slice H1, build task B2; design `docs/bp/hr/h1-module-shell.md` section 3.2; owner
  decisions D-276 and D-277): the per-user list of Chief HR Officers.

  The list lives in the `hr` module's own tenant row (`tenant_modules.settings["hr_officers"]`, a
  list of tenant user ids). It is the only source of the `:HrAccess` permission for a user:
  `Letflow.Plugs.Authorize` asks `grants_for/2` at the request edge and puts the answer into
  `AccessContext.user_grants`. A missing, uninstalled or unreadable row, or a stored value that is
  not a list of strings, reads as no grant (fail closed). Module upgrades never write the key, so
  an upgrade cannot widen or narrow a tenant; the list is empty after install (nobody has HR until
  the administrator names someone).

  The tenant is the `prefix` only (INV-1), never a request field; a list stored in another tenant's
  schema is never read. `put/4` replaces the whole list, refuses a user id that is not a user of the
  tenant (`:user_not_found`, looked up with the tenant prefix) and appends one audit line in the same
  transaction: who, when, the ids added and removed, the reason (user ids only, no personal data).
  No masking, encryption, reveal action or read log (D-277, postponed).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.Identity
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo

  require Logger

  @module_id "hr"
  @key "hr_officers"
  @signers_key "hr_order_signers"
  @max_officers 200
  @max_reason_bytes 500

  @doc "The permissions a user holds through the list: `[:HrAccess]` for a listed user, else `[]`."
  @spec grants_for(String.t() | term(), String.t() | term()) :: [atom()]
  def grants_for(user_id, prefix) when is_binary(user_id) and is_binary(prefix) do
    if user_id in list(prefix), do: [:HrAccess], else: []
  end

  def grants_for(_user_id, _prefix), do: []

  @doc """
  H7-2 (design `docs/bp/hr/h7-bonus-director-open-processes.md` D2): the permissions a user holds
  for the director's read of orders: `[:HrOrdersSignRead]` for a user named in the second list
  `hr_order_signers` of the same tenant row, and for an officer of `hr_officers` (the Chief HR
  Officer sees everything in HR); else `[]`. The tenant administrator is on neither list by being
  one.
  """
  @spec signer_grants_for(String.t() | term(), String.t() | term()) :: [atom()]
  def signer_grants_for(user_id, prefix) when is_binary(user_id) and is_binary(prefix) do
    case fetch_settings(prefix) do
      nil ->
        []

      settings ->
        if user_id in from_settings(settings, @signers_key) or
             user_id in from_settings(settings, @key),
           do: [:HrOrdersSignRead],
           else: []
    end
  end

  def signer_grants_for(_user_id, _prefix), do: []

  @doc "The stored list of order signer (director) user ids of `prefix`; `[]` on any doubt."
  @spec signers(String.t()) :: [String.t()]
  def signers(prefix) when is_binary(prefix) do
    case fetch_settings(prefix) do
      nil -> []
      settings -> from_settings(settings, @signers_key)
    end
  end

  def signers(_other), do: []

  defp fetch_settings(prefix) do
    case fetch_row(prefix) do
      %TenantModule{settings: settings} -> settings
      _ -> nil
    end
  rescue
    error ->
      Logger.error("hr_officers_load_failed kind=#{inspect(error.__struct__)}")
      nil
  end

  @doc "The stored list of officer user ids of the tenant schema `prefix`; `[]` on any doubt."
  @spec list(String.t()) :: [String.t()]
  def list(prefix) when is_binary(prefix) do
    case fetch_row(prefix) do
      %TenantModule{settings: settings} -> from_settings(settings)
      _ -> []
    end
  rescue
    error ->
      Logger.error("hr_officers_load_failed kind=#{inspect(error.__struct__)}")
      []
  end

  def list(_other), do: []

  @doc "The officer list of a settings map; anything that is not a list of strings reads as `[]`."
  @spec from_settings(term()) :: [String.t()]
  def from_settings(settings), do: from_settings(settings, @key)

  @doc false
  def from_settings(settings, key) when is_map(settings) do
    case Map.get(settings, key) do
      ids when is_list(ids) ->
        if Enum.all?(ids, &is_binary/1), do: Enum.uniq(ids), else: []

      _ ->
        []
    end
  end

  def from_settings(_settings, _key), do: []

  @doc """
  Replaces the list with `ids` (uuids of users of the tenant), keeping every other settings key,
  and appends an audit line in the same transaction. `actor` is `%{user_id:, trace_id:}`.
  """
  @spec put(String.t(), term(), term(), map()) ::
          {:ok, [String.t()]}
          | {:error,
             :invalid_officers | :invalid_reason | :user_not_found | :not_installed | term()}
  def put(prefix, ids, reason, actor) when is_binary(prefix) do
    with {:ok, reason} <- check_reason(reason),
         {:ok, ids} <- normalise(ids) do
      do_put(prefix, ids, reason, actor, @key, "hr.officers_changed")
    end
  end

  def put(_prefix, _ids, _reason, _actor), do: {:error, :invalid_officers}

  @doc """
  H7-2: replaces the list of the director's order signers (`hr_order_signers`, the holders of
  `:HrOrdersSignRead`) with the same rules and the same audit line as `put/4` (action
  `hr.order_signers_changed`). The officer list is not touched.
  """
  @spec put_signers(String.t(), term(), term(), map()) :: {:ok, [String.t()]} | {:error, term()}
  def put_signers(prefix, ids, reason, actor) when is_binary(prefix) do
    with {:ok, reason} <- check_reason(reason),
         {:ok, ids} <- normalise(ids) do
      do_put(prefix, ids, reason, actor, @signers_key, "hr.order_signers_changed")
    end
  end

  def put_signers(_prefix, _ids, _reason, _actor), do: {:error, :invalid_officers}

  defp check_reason(reason) when is_binary(reason) do
    trimmed = String.trim(reason)

    if byte_size(reason) <= @max_reason_bytes and trimmed != "",
      do: {:ok, trimmed},
      else: {:error, :invalid_reason}
  end

  defp check_reason(_other), do: {:error, :invalid_reason}

  # Byte/count bound first, then the uuid shape; a non-uuid id is a user that does not exist.
  defp normalise(ids) when is_list(ids) and length(ids) <= @max_officers do
    if Enum.all?(ids, &is_binary/1) do
      cast = Enum.map(ids, &Ecto.UUID.cast/1)

      if Enum.all?(cast, &match?({:ok, _}, &1)),
        do: {:ok, cast |> Enum.map(&elem(&1, 1)) |> Enum.uniq()},
        else: {:error, :user_not_found}
    else
      {:error, :invalid_officers}
    end
  end

  defp normalise(_other), do: {:error, :invalid_officers}

  defp do_put(prefix, ids, reason, actor, key, action) do
    Repo.transaction(fn ->
      row =
        case Repo.one(
               from(t in TenantModule,
                 where: t.module_id == ^@module_id and t.status == :active,
                 lock: "FOR UPDATE"
               ),
               prefix: prefix
             ) do
          nil -> Repo.rollback(:not_installed)
          row -> row
        end

      before = from_settings(row.settings, key)

      Enum.each(ids -- before, fn id ->
        case Identity.get_user(id, prefix: prefix) do
          {:ok, _user} -> :ok
          _ -> Repo.rollback(:user_not_found)
        end
      end)

      # Not `Installs.put_settings/3`: the module declares no settings schema (an operator-facing
      # settings form would otherwise expose the list); the key is written by this context only.
      case row
           |> TenantModule.settings_changeset(%{
             settings: Map.put(row.settings || %{}, key, ids)
           })
           |> Repo.update(prefix: prefix) do
        {:ok, _} -> :ok
        {:error, why} -> Repo.rollback(why)
      end

      list_name = if key == @key, do: "officers", else: "signers"

      attrs = %{
        actor_id: actor.user_id,
        action: action,
        resource_type: "hr_officers",
        resource_id: @module_id,
        before_state: %{list_name => before},
        after_state: %{
          list_name => ids,
          "added" => ids -- before,
          "removed" => before -- ids,
          "reason" => reason,
          "trace_id" => Map.get(actor, :trace_id)
        },
        trace_id: Map.get(actor, :trace_id)
      }

      case Audit.insert_entry(Repo, attrs, prefix) do
        {:ok, _} -> ids
        {:error, why} -> Repo.rollback({:audit_failed, why})
      end
    end)
  end

  defp fetch_row(prefix),
    do: Repo.get_by(TenantModule, [module_id: @module_id, status: :active], prefix: prefix)
end

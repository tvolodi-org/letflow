defmodule Letflow.TenantFirstAdminReset do
  @moduledoc """
  T-4483: the platform administrator's action "re-issue the first administrator's one-time password"
  for ANOTHER tenant (owner case of 11 Dec 2026: the welcome mail was refused, lost or failed).

  The steps: find the tenant's first administrator (the oldest pending administrator grant of the
  tenant: an open grant names the e-mail, a bound grant names the user), record that the reset was
  asked for (T-5450: an entry that exists even when a later step fails), ask the tenant provisioner
  for a NEW one-time password (`RealmProvisioner.reset_first_admin/2`, same bearer token and URL as the
  realm create call), try to mail it ONCE through the app mailer after the outbound allow-list of the
  platform tenant (G14, the same list the registration notice uses), and answer which of
  `mailed | refused_allow_list | failed` happened.

  Never leaves the tenant without a way in: when the mail is refused or failed the password is part
  of the answer to the platform administrator. When it was mailed the answer does not repeat it.

  ## What is never kept (decisions 0072 D1, 0085 D6, INV-4)

  Letflow handles no password. The password lives in one local variable from the provisioner's answer
  to the mail send and the answer; it is in no log line, no audit entry, no state and no error. The audit
  entry (platform chain only, no tenant-chain entry names the operator) holds the mail outcome and
  nothing else.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.{Audit, Identity, OutboundDestinations, PlatformTenant, Repo}
  alias Letflow.Identity.{PendingAdminGrant, PendingAdminGrants, User}
  alias Letflow.Notifications.Address
  alias Letflow.Signup
  alias Letflow.Signup.{Mailer, Messages, Provisioning, RealmProvisioner}

  @type mail :: :mailed | :refused_allow_list | :failed
  @type error ::
          :not_found
          | :not_configured
          | :no_first_admin
          | :first_admin_unknown
          | :provisioner_failed
          | :audit_failed

  @doc """
  Runs the action for `tenant` (a `Letflow.Identity.Tenant`) on behalf of `actor_id`.

  `{:ok, %{mail: mail, password: String.t() | nil, admin_email: String.t()}}` -- `password` is
  present unless the mail went out.
  """
  @spec run(Identity.Tenant.t(), Ecto.UUID.t(), String.t() | nil) ::
          {:ok, %{mail: mail(), password: String.t() | nil, admin_email: String.t()}}
          | {:error, error()}
  def run(%{id: tenant_id}, actor_id, trace_id) do
    with {:ok, email} <- first_admin_email(tenant_id),
         :ok <- configured(),
         :ok <- audit_request(tenant_id, actor_id, trace_id),
         {:ok, password} <- reset(tenant_id),
         mail = send_mail(email, password),
         :ok <- audit(tenant_id, actor_id, trace_id, mail) do
      {:ok,
       %{mail: mail, password: if(mail == :mailed, do: nil, else: password), admin_email: email}}
    end
  end

  @doc """
  The address of the tenant's first administrator: the address the provisioner's account was made
  with. A tenant administrator can change the user's e-mail (`PATCH /users/:id`), so for a bound
  grant it is the address BEFORE the first change in the tenant's audit chain (T-5450).

  The oldest grant of the tenant is the first administrator's: an open grant names the e-mail, a
  bound grant names the user (and the user's e-mail). `{:error, :no_first_admin}` when the tenant
  has no such grant, or when it was never provisioned (no tenant schema).

  T-4484: the platform administrator names the address in the confirm step of the row action, so
  the screen reads it here -- the SAME read the action itself uses, never a second rule.
  """
  @spec first_admin_email(Ecto.UUID.t()) :: {:ok, String.t()} | {:error, :no_first_admin}
  def first_admin_email(tenant_id) do
    with {:ok, prefix} <- PendingAdminGrants.registered_prefix(tenant_id),
         [%{grant: grant} | _rest] <- PendingAdminGrants.list(prefix: prefix),
         email when is_binary(email) <- grant_email(grant, prefix) do
      {:ok, email}
    else
      _none -> {:error, :no_first_admin}
    end
  end

  defp configured do
    if Provisioning.provisioner_ready?(), do: :ok, else: {:error, :not_configured}
  end

  defp reset(tenant_id) do
    case RealmProvisioner.reset_first_admin(tenant_id, Signup.config()) do
      {:ok, password} -> {:ok, password}
      {:error, :not_found} -> {:error, :not_found}
      {:error, :first_admin_unknown} -> {:error, :first_admin_unknown}
      {:error, code} when code in [:not_configured, :bad_url] -> {:error, :not_configured}
      {:error, _other} -> {:error, :provisioner_failed}
    end
  rescue
    _exception -> {:error, :provisioner_failed}
  end

  # The address of a grant: an open grant names the e-mail, a bound grant the user it became.
  defp grant_email(%PendingAdminGrant{} = grant, prefix) do
    case PendingAdminGrant.state(grant) do
      :open ->
        grant.email_key

      :bound ->
        case Repo.get(User, grant.consumed_by_user_id, prefix: prefix) do
          %User{email: email} = user -> original_email(user.id, prefix) || email
          nil -> nil
        end

      :revoked ->
        nil
    end
  end

  # The `email` in the `before_state` of the first audit entry that changed it, or nil when no
  # entry did. Audit entries are append-only, so a tenant administrator cannot remove one.
  defp original_email(user_id, prefix) do
    Repo.one(
      from(e in Audit.Entry,
        where: e.resource_type == "user" and e.resource_id == ^user_id,
        where:
          fragment(
            "lower(btrim(?->>'email')) <> lower(btrim(?->>'email'))",
            e.before_state,
            e.after_state
          ),
        order_by: [asc: e.timestamp, asc: e.id],
        limit: 1,
        select: fragment("?->>'email'", e.before_state)
      ),
      prefix: prefix
    )
  end

  defp send_mail(email, password) do
    with {:ok, prefix} <- PlatformTenant.platform_prefix(),
         {:ok, domain} <- Address.domain(email),
         :ok <- OutboundDestinations.check(prefix, "email", domain) do
      message = Messages.first_credential("en", email, password)

      case Mailer.deliver_now(Map.put(message, :to, email)) do
        :ok -> :mailed
        {:error, :failed} -> :failed
      end
    else
      {:error, code} when code in [:destination_not_allowed, :channel_not_allowed] ->
        :refused_allow_list

      _other ->
        :failed
    end
  end

  defp audit_request(tenant_id, actor_id, trace_id) do
    with {:ok, prefix} <- PlatformTenant.platform_prefix(),
         {:ok, _entry} <-
           Audit.insert_entry(
             Repo,
             %{
               actor_id: actor_id,
               action: "platform.tenant_first_admin.reset_requested",
               resource_type: "tenant",
               resource_id: tenant_id,
               before_state: nil,
               after_state: nil,
               trace_id: trace_id
             },
             prefix
           ) do
      :ok
    else
      _failed -> {:error, :audit_failed}
    end
  end

  defp audit(tenant_id, actor_id, trace_id, mail) do
    with {:ok, prefix} <- PlatformTenant.platform_prefix(),
         {:ok, _entry} <-
           Audit.insert_entry(
             Repo,
             %{
               actor_id: actor_id,
               action: "platform.tenant_first_admin.reset",
               resource_type: "tenant",
               resource_id: tenant_id,
               before_state: nil,
               after_state: %{"mail" => Atom.to_string(mail)},
               trace_id: trace_id
             },
             prefix
           ) do
      :ok
    else
      _failed -> {:error, :audit_failed}
    end
  end
end

defmodule Letflow.PlatformProcesses.TenantDataPrecheck do
  @moduledoc """
  T-4268: the refusals of the tenant-creation form that a person can fix by typing something else,
  answered AT THE FORM and not after it.

  The steps of `platform.register_tenant` (`tenant.validate`, `tenant.create`, `tenant.record_onboarding`,
  `tenant.bind_realm`, the realm step) run AFTER the `tenant_data` task is completed, outside the
  completion. A refusal there parks the instance in ERROR: the form cannot be retried, and the web
  showed only "The action failed". So before `Engine.complete_task/3` the completion of the task
  `tenant_data` of a platform definition that calls `tenant.validate` is checked here, with the same
  rules the steps use (`TenantValidate`, `TenantProvisioner.Request.hostname/2`, the onboarding
  record, the e-mail rule of the realm step). A refusal is `{:error, {field, code}}`; nothing is
  written, the task stays pending and the person corrects the form and completes it again.

  The code is a closed atom set below; no value of the form is echoed or logged. A value that is
  absent is not judged here (the step's own input check and the form's `required` list do that).
  A check that needs the identity server (does the realm exist) is NOT made here: it is a network
  probe and the step's own answer stays authoritative.
  """

  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.InstanceDefinitionSnapshot
  alias Letflow.Engine.Task
  alias Letflow.Identity
  alias Letflow.Identity.Tenant
  alias Letflow.PlatformFunctions.Impl.TenantValidate
  alias Letflow.PlatformTenant
  alias Letflow.Repo
  alias Letflow.Signup.Provisioning
  alias Letflow.TenantProvisioner

  @node "tenant_data"
  @max_email_bytes 254
  @max_slug_bytes 255

  @type field :: String.t()
  @type code ::
          :slug_invalid
          | :slug_reserved
          | :slug_taken
          | :slug_purged
          | :name_invalid
          | :hostname_invalid
          | :hostname_suffix
          | :hostname_no_suffix
          | :hostname_taken
          | :email_invalid
          | :provisioner_not_configured

  @doc "The node id of the form this module checks."
  @spec node_id() :: String.t()
  def node_id, do: @node

  @doc """
  `:ok` when the task is not that form or the values pass, else
  `{:error, {:tenant_data_refused, field, code, extra}}` (a tag no other error of the engine
  carries; `extra` is a map of closed, non-secret facts: the allowed hostname suffixes for a
  hostname refusal, else empty). `body` is the completion body (the output variables, or a map
  holding them under `output_variables`).
  """
  @spec check(term(), String.t(), term()) ::
          :ok | {:error, {:tenant_data_refused, field(), code(), map()}}
  def check(task_id, prefix, body) when is_binary(prefix) and is_binary(task_id) do
    with true <- PlatformTenant.platform_prefix?(prefix),
         {:ok, nodes} <- register_tenant_form(task_id, prefix) do
      derive? = Enum.any?(nodes, &calls?(&1, "tenant.derive_hostname"))

      case check_values(values(body), derive?) do
        :ok -> :ok
        {:error, {field, code}} -> {:error, {:tenant_data_refused, field, code, extra(code)}}
      end
    else
      _not_the_form -> :ok
    end
  rescue
    # INV-8: a lookup that fails is not a refusal of the person; the step answers as before.
    _exception -> :ok
  end

  def check(_task_id, _prefix, _body), do: :ok

  @doc """
  The same rules over the values of the form (a map of field name to value). `derive?` is true when
  the definition of the instance derives an empty hostname (v6, D-270): the derived value is then
  judged like a typed one; a v5 instance leaves an empty hostname empty.
  """
  @spec check_values(map(), boolean()) :: :ok | {:error, {field(), code()}}
  def check_values(values, derive? \\ true) when is_map(values) do
    with :ok <- check_slug(Map.get(values, "slug"), Map.get(values, "name")),
         :ok <- check_name(Map.get(values, "name")),
         :ok <- check_hostname(Map.get(values, "hostname"), Map.get(values, "slug"), derive?),
         :ok <- check_email(Map.get(values, "admin_email")) do
      check_provisioner(Map.get(values, "admin_email"), Map.get(values, "realm_id"))
    end
  end

  # The allowed suffixes are configuration, not secret: the form names them to the person.
  defp extra(code) when code in [:hostname_suffix, :hostname_no_suffix],
    do: %{"suffixes" => TenantProvisioner.Config.allowed_hostname_suffixes()}

  defp extra(_code), do: %{}

  defp values(%{"output_variables" => %{} = nested}), do: nested
  defp values(%{} = body), do: body
  defp values(_other), do: %{}

  defp register_tenant_form(task_id, prefix) do
    with {:ok, id} <- Ecto.UUID.cast(task_id),
         %Task{node_id: @node, instance_id: instance_id} <- Repo.get(Task, id, prefix: prefix),
         %InstanceDefinitionSnapshot{graph: raw} <-
           Repo.get(InstanceDefinitionSnapshot, instance_id, prefix: prefix),
         {:ok, %Graph{nodes: nodes}} <- Graph.from_map(raw) do
      if Enum.any?(nodes, &calls?(&1, "tenant.validate")), do: {:ok, nodes}, else: :error
    else
      _other -> :error
    end
  end

  defp calls?(%Graph.Node{attributes: %{"platform_call" => %{"function" => function}}}, name),
    do: function == name

  defp calls?(_node, _name), do: false

  defp absent?(nil), do: true
  defp absent?(value) when is_binary(value), do: String.trim(value) == ""
  defp absent?(_value), do: false

  defp check_slug(slug, _name) when slug in [nil, ""], do: {:error, {"slug", :slug_invalid}}

  defp check_slug(slug, name) do
    cond do
      # Byte bound first: no per-character work on an oversized value (the step bounds it again).
      not is_binary(slug) or byte_size(slug) > @max_slug_bytes ->
        {:error, {"slug", :slug_invalid}}

      Tenant.reserved_slug?(slug) ->
        {:error, {"slug", :slug_reserved}}

      true ->
        validate_slug(slug, name)
    end
  end

  defp validate_slug(slug, name) do
    # `tenant.validate` byte-bounds and refuses the slug and the display name; an absent name is
    # judged by `check_name/1` and by the form's own required list.
    name = if is_binary(name) and name != "", do: name, else: "-"

    case TenantValidate.run(%{inputs: %{"slug" => slug, "name" => name}}) do
      {:ok, _} -> :ok
      {:error, :platform_call_duplicate_slug} -> {:error, {"slug", :slug_taken}}
      {:error, :platform_call_tenant_purged} -> {:error, {"slug", :slug_purged}}
      {:error, _other} -> {:error, {"slug", :slug_invalid}}
    end
  end

  defp check_name(nil), do: :ok

  defp check_name(name) when is_binary(name) do
    if byte_size(name) <= 255 and String.valid?(name),
      do: :ok,
      else: {:error, {"name", :name_invalid}}
  end

  defp check_name(_other), do: {:error, {"name", :name_invalid}}

  defp check_hostname(host, slug, derive?) do
    cond do
      absent?(host) and derive? -> check_derived_hostname(slug)
      absent?(host) -> :ok
      not is_binary(host) or byte_size(host) > 253 -> {:error, {"hostname", :hostname_invalid}}
      true -> check_hostname_shape(host, slug)
    end
  end

  # The same rule as the API door (`TenantProvisioner.Request.hostname/2`): with no allowed suffix
  # configured every hostname is refused, as the door does.
  defp check_hostname_shape(host, slug) do
    case TenantProvisioner.Config.allowed_hostname_suffixes() do
      [] ->
        {:error, {"hostname", :hostname_no_suffix}}

      suffixes ->
        case TenantProvisioner.Request.hostname(host, suffixes) do
          {:ok, _normal} -> hostname_free(host, slug)
          {:error, _field} -> {:error, {"hostname", :hostname_suffix}}
        end
    end
  end

  # D-270: an EMPTY hostname becomes the short name, a dot and the first allowed suffix
  # (`derive_hostname` step of v6); the derived value is judged like a typed one. No allowed suffix:
  # the hostname stays empty and nothing is judged.
  defp check_derived_hostname(slug) when is_binary(slug) do
    case TenantProvisioner.Request.derive_hostname(
           slug,
           TenantProvisioner.Config.allowed_hostname_suffixes()
         ) do
      :none -> :ok
      {:ok, derived} -> hostname_free(derived, slug)
      {:error, _field} -> {:error, {"hostname", :hostname_invalid}}
    end
  end

  defp check_derived_hostname(_slug), do: :ok

  defp hostname_free(host, slug) do
    case Identity.safe_get_tenant_by_hostname(host, "tenant_data_precheck") do
      {:ok, %{slug: owner}} when owner != slug -> {:error, {"hostname", :hostname_taken}}
      _free_or_same_tenant -> :ok
    end
  end

  defp check_email(email) do
    cond do
      absent?(email) ->
        :ok

      is_binary(email) and byte_size(email) in 3..@max_email_bytes and String.valid?(email) and
          email =~ ~r/\A[^\s@]+@[^\s@]+\z/ ->
        :ok

      true ->
        {:error, {"admin_email", :email_invalid}}
    end
  end

  defp check_provisioner(email, realm) do
    if not absent?(email) and absent?(realm) and not Provisioning.provisioner_ready?(),
      do: {:error, {"admin_email", :provisioner_not_configured}},
      else: :ok
  end
end

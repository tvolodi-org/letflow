defmodule Letflow.Engine.ModuleStep do
  @moduledoc """
  The RUN-TIME reads of a `module_call` step (T-3192, D-204 task P2b of
  `docs/design-module-process-conversion.md` section 3.2): what the step calls, and whether it
  may run now.

  ## Where it runs

  `Letflow.Engine` runs a `module_call` step in the transaction that ENTERS its node (a start or
  a human task completion, and the next `module_call` of the same chain), AFTER that command's own
  writes, through the apply of a service step (the R5 plan of `module_writes`: type locks, the
  handler calls, the entity-writes-applied and step-completed events, the audit
  rows, then the token moves on). A refusal rolls the WHOLE command back: nothing is half done, the
  task stays pending and the caller gets the answer of a refused `module_writes` completion. The
  retry is the caller's repeat of the command (a platform call instead parks in ERROR plus the
  DLQ, because it runs outside every transaction).

  This module writes nothing and calls no handler. A CORE step (T-3048,
  `Letflow.PlatformFunctions.ApprovalFamily`) has no handler, no permission and no module: its
  authority is the signed document and the active activator, and `Letflow.Engine.ApprovalStep`
  is its body.

  ## The authority

  Not the module's owner stamp: the catalogue entry and the SIGNED activator (design 1.4), read
  again at every run, as `Letflow.PlatformFunctions.Guard` does for a platform call:

    * the node names a MODULE entry of the compiled catalogue, and the pinned graph still obeys
      the source rules of activation;
    * the definition is not flagged for reactivation and its `activated_by` document verifies;
    * the document records the entry's name and permission, and the node's ledger consent comes
      from it (never from the snapshot);
    * the activator is still an active user who holds the entry's permission now (the module
      system activator: `Letflow.PlatformFunctions.ShippedModuleAuthority` instead, T-3555);
    * the module is installed in this tenant with the compiled manifest
      (`Letflow.PlatformFunctions.ModuleTenantRule`).

  Fail closed: every refusal is a typed tuple with a stable public error and a closed audit
  detail atom (INV-4, INV-5, INV-8). On `:activator_lost_permission` the engine marks a
  tenant-owned definition `needs_reactivation` after the command rolled back (T-3046,
  `Letflow.Definitions.Reactivation.mark_lost_call_authority/2`), so a person who holds the
  permission can switch it on again and the waiting instances heal (decision 0094).
  """

  alias Letflow.Api.Authorization
  alias Letflow.Definitions.ActivatedBy
  alias Letflow.Definitions.Graph
  alias Letflow.Definitions.ModuleCalls
  alias Letflow.Definitions.PlatformCalls
  alias Letflow.Identity
  alias Letflow.Modules.ProcessActivator
  alias Letflow.PlatformFunctions.Entry
  alias Letflow.PlatformFunctions.ModuleTenantRule
  alias Letflow.PlatformFunctions.ShippedModuleAuthority
  alias Letflow.PlatformTenant

  @typedoc "The public error of a refused step: the shapes a refused `module_writes` completion has."
  @type public_error ::
          :entity_write_needs_reactivation
          | :module_upgrade_required
          | {:entity_write_refused, non_neg_integer(), atom()}

  @typedoc """
  What the engine needs to run one step. `kind` is `:module` (a write handler, `line`) or `:core`
  (an approval call; `line` is nil and `args` are its constants).
  """
  @type authority :: %{
          kind: :module | :core,
          entry: Letflow.PlatformFunctions.Entry.t(),
          args: map(),
          function: String.t(),
          line: map() | nil,
          writes: [String.t()],
          activator_id: Ecto.UUID.t(),
          credential: :oidc | nil,
          ledger_consent_nodes: [String.t()]
        }

  @doc """
  The `module_writes`-shaped lines of every `module_call` step of `graph` that names a module
  entry, in node order: what the engine prepares the type instances for and locks.
  """
  @spec lines(Graph.t() | term()) :: [map()]
  def lines(%Graph{nodes: nodes}) when is_list(nodes) do
    nodes
    |> ModuleCalls.declared_nodes()
    |> Enum.flat_map(fn {_node, call} ->
      case ModuleCalls.entry(call) do
        {:ok, %Entry{family: :core}} -> []
        {:ok, entry} -> [line(call, entry)]
        {:error, :not_found} -> []
      end
    end)
  end

  def lines(_graph), do: []

  # The handler call of an entry: the entry name is "<module id>.<handler name>".
  defp line(_call, %Entry{family: :core}), do: nil

  defp line(call, entry) do
    %{
      "module" => entry.family,
      "handler" => String.replace_prefix(entry.name, entry.family <> ".", ""),
      "args" => Map.get(call, "args", %{})
    }
  end

  @doc """
  The authority of the step `node` of the pinned graph `graph`, for the definition row
  `definition` in `prefix`: `{:ok, authority}` or `{:error, public_error, audit_detail}`.
  """
  @spec authorize(Graph.Node.t(), Graph.t(), map(), String.t()) ::
          {:ok, authority()} | {:error, public_error(), atom()}
  def authorize(
        %Graph.Node{attributes: attributes} = node,
        %Graph{nodes: nodes},
        definition,
        prefix
      )
      when is_binary(prefix) do
    call = if is_map(attributes), do: Map.get(attributes, "module_call"), else: nil

    with {:ok, entry} <- check_entry(call),
         :ok <- check_sources(node, nodes),
         {:ok, activated_by} <- check_document(definition, prefix),
         {:ok, activator_id} <- check_recorded(activated_by, entry),
         :ok <- check_activator(activator_id, entry, definition, prefix),
         :ok <- check_tenant(entry, prefix) do
      {:ok,
       %{
         kind: if(Entry.core?(entry), do: :core, else: :module),
         entry: entry,
         args: Map.get(call, "args", %{}),
         function: entry.name,
         line: line(call, entry),
         # T-3451: the variables the step declares it writes (the entry's outputs, checked above).
         writes: PlatformCalls.declared_write_names(call),
         activator_id: activator_id,
         credential: credential(activated_by),
         ledger_consent_nodes: consent_nodes(activated_by)
       }}
    end
  end

  defp check_entry(call) do
    case ModuleCalls.entry(call) do
      {:ok, entry} -> {:ok, entry}
      {:error, :not_found} -> refused(:handler_unknown)
    end
  end

  # The activation rules about WHO may write what the call reads, and what it may write
  # (T-3451), again on the pinned snapshot.
  defp check_sources(node, nodes) do
    case ModuleCalls.source_violations(node, nodes) ++
           ModuleCalls.output_violations(node, nodes) do
      [] -> :ok
      _violations -> refused(:source_refused)
    end
  end

  defp check_document(%{needs_reactivation_at: %DateTime{}}, _prefix),
    do: reactivation(:needs_reactivation)

  defp check_document(%{activated_by: activated_by} = definition, prefix) do
    case ActivatedBy.verify(activated_by, definition, prefix) do
      {:ok, :verified} -> {:ok, activated_by}
      {:error, _reason} -> reactivation(:signature_invalid)
    end
  end

  defp check_recorded(
         %{"user_id" => user_id, "permissions" => permissions, "module_functions" => functions},
         entry
       )
       when is_list(permissions) and is_list(functions) do
    with {:ok, uuid} <- Ecto.UUID.cast(user_id),
         true <- entry.name in functions,
         true <- recorded_permission?(entry, permissions) do
      {:ok, uuid}
    else
      _not_recorded -> reactivation(:not_recorded)
    end
  end

  defp check_recorded(_document, _entry), do: reactivation(:not_recorded)

  defp recorded_permission?(%Entry{permission: nil}, _permissions), do: true

  defp recorded_permission?(entry, permissions),
    do: Atom.to_string(entry.permission) in permissions

  # T-3555: the system activator is NEVER judged by roles, only by the shipped-row rule.
  defp check_activator(activator_id, entry, definition, prefix) do
    if activator_id == ProcessActivator.id(),
      do: check_system(ShippedModuleAuthority.accepts?(definition, entry, prefix)),
      else: check_person(activator_id, entry, prefix)
  end

  defp check_system(true), do: :ok
  defp check_system(false), do: reactivation(:activator_lost_permission)

  defp check_person(activator_id, entry, prefix) do
    case Identity.get_user(activator_id, prefix: prefix) do
      {:ok, %{status: :active}} -> check_permission(activator_id, entry, prefix)
      _inactive_or_absent -> reactivation(:activator)
    end
  end

  @doc """
  True when `activator_id` is an ACTIVE user who holds `permission` in this tenant NOW.

  The same question the run-time `module_call` authority asks (`check_permission/3` below),
  asked of one permission atom instead of one catalogue entry, so the SUB_PROCESS fence of
  D-204 P7 (the permission rule of the design record 9.2(d): "the parent's activator holds every
  entry permission of the child") reads the ONE resolution this codebase has for "does this user
  hold this permission" -- never a second one that could drift from it.
  """
  @spec holds_permission?(Ecto.UUID.t(), atom(), String.t()) :: boolean()
  def holds_permission?(activator_id, permission, prefix)
      when is_binary(activator_id) and is_atom(permission) and is_binary(prefix) do
    case Identity.get_user(activator_id, prefix: prefix) do
      {:ok, %{status: :active}} -> permission_allowed?(activator_id, permission, prefix)
      _inactive_or_absent -> false
    end
  end

  defp check_permission(_activator_id, %Entry{permission: nil}, _prefix), do: :ok

  defp check_permission(activator_id, entry, prefix) do
    if permission_allowed?(activator_id, entry.permission, prefix),
      do: :ok,
      else: reactivation(:activator_lost_permission)
  end

  defp permission_allowed?(activator_id, permission, prefix) do
    platform? = PlatformTenant.platform_prefix?(prefix)

    roles =
      activator_id
      |> Identity.list_effective_role_names(prefix: prefix)
      |> Authorization.effective_roles(platform?)

    ctx = %Authorization.AccessContext{
      user_id: activator_id,
      roles: roles,
      platform_tenant?: platform?
    }

    Authorization.evaluate_access(ctx, permission).kind == :Allow
  end

  defp check_tenant(%Entry{family: :core}, _prefix), do: :ok

  defp check_tenant(entry, prefix) do
    case ModuleTenantRule.check(entry, prefix) do
      :ok ->
        :ok

      {:error, :module_write_upgrade_required} ->
        {:error, :module_upgrade_required, :hash_mismatch}

      {:error, :module_write_hash_mismatch} ->
        refused(:hash_mismatch)

      {:error, _not_installed} ->
        refused(:module_not_installed)
    end
  end

  defp refused(detail), do: {:error, {:entity_write_refused, 0, :write_not_permitted}, detail}
  defp reactivation(detail), do: {:error, :entity_write_needs_reactivation, detail}

  # From the VERIFIED document only (REQ-688): an absent key authorises nothing.
  defp credential(%{"credential" => "oidc"}), do: :oidc
  defp credential(_document), do: nil

  defp consent_nodes(%{"ledger_consent_nodes" => ids}) when is_list(ids),
    do: Enum.filter(ids, &is_binary/1)

  defp consent_nodes(_document), do: []
end

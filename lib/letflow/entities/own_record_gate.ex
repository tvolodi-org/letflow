defmodule Letflow.Entities.OwnRecordGate do
  @moduledoc """
  REQ-629 AC2 (INV-2, INV-5; owner decision 2027-01-02): a caller who is not a tenant-wide reader
  reads only their OWN exam sessions on the generic entity read paths.

  The tenant-wide reader is the holder of `:TasksReadAll` (`Authorization.reads_all_tasks?/2`: the
  two administrators, the process designer and operator, the tenant auditor). Everyone else that
  reaches these paths (a task worker, a storekeeper, no principal at all) is narrowed, and the
  rule names no role (D-129). It does not depend on any `user_entity_type_grants` row: a grant
  opens the TYPE (`TypeAccess`), never another user's rows.

  For a narrowed caller:

    * `session` (the type with an owner column) answers only the rows whose `user_id` is the
      caller (`narrow_request/2`), and a record read by id only for an owned record
      (`record_readable?/4`);
    * the types that hang off a session (answers, events, questions, scores, certificate) carry no
      owner column, so they are refused like an absent type (`denied_types/2`);
    * none of these types can be a join target or a `through` entity: a joined row is not covered
      by the primary's filter (`denied_types/2`).

  The candidate's own routes under `/modules/exam` are ownership-checked on their own and do not
  use this module.
  """

  alias Letflow.Api.Authorization
  alias Letflow.PlatformTenant
  alias Letflow.Entities.Record.Latest

  @owner_fields %{"session" => "user_id"}
  @child_types ~w(session_answer session_event session_question session_question_score certificate)

  @typedoc "`:all`: not narrowed. `{:own, user_id}`: own rows only (`nil`: no principal, nothing)."
  @type access :: :all | {:own, String.t() | nil}

  @doc """
  The access of the request's caller, from the server-resolved `auth_context` alone (no query).
  No context, no roles or no user id is the narrowest answer.
  """
  @spec access(Plug.Conn.t()) :: access()
  def access(%Plug.Conn{} = conn) do
    ctx = Map.get(conn.assigns, :auth_context) || %{}
    platform_tenant? = PlatformTenant.platform_tenant?(Map.get(ctx, :tenant_id))
    roles = Authorization.effective_roles(Map.get(ctx, :roles, []), platform_tenant?)

    if Authorization.reads_all_tasks?(roles, platform_tenant?),
      do: :all,
      else: {:own, Map.get(ctx, :user_id)}
  end

  @doc "The types of `request` (a query or aggregate request) refused to this caller."
  @spec denied_types(access(), map()) :: MapSet.t(String.t())
  def denied_types(:all, _request), do: MapSet.new()

  def denied_types({:own, user_id}, request) do
    joined =
      for join <- Map.get(request, :join) || [],
          type <- [Map.get(join, :entity_type), Map.get(join, :through)],
          Map.has_key?(@owner_fields, type),
          do: type

    unowned = if is_nil(user_id), do: Map.keys(@owner_fields), else: []

    MapSet.new(@child_types ++ joined ++ unowned)
  end

  @doc """
  `request` with the caller's ownership filter added when its primary type has an owner column.
  Apply it AFTER the request guard (`RequestAccess.check/4`) and before the query is compiled.
  """
  @spec narrow_request(access(), map()) :: map()
  def narrow_request({:own, user_id}, %{entity_type: type} = request)
      when is_binary(user_id) and is_map_key(@owner_fields, type) do
    own = %{field: Map.fetch!(@owner_fields, type), op: :eq, value: user_id}
    Map.put(request, :filters, [own | Map.get(request, :filters) || []])
  end

  def narrow_request(_access, request), do: request

  @doc """
  Whether the record-by-id paths (history, attachments) may answer for this record. Anything but
  a record proven to be the caller's own is refused for a narrowed caller (fail closed). For a
  type outside this gate it is `true`: absence is decided by the route itself.
  """
  @spec record_readable?(access(), String.t(), Ecto.UUID.t(), String.t()) :: boolean()
  def record_readable?(:all, _entity_type, _record_id, _prefix), do: true

  def record_readable?({:own, user_id}, entity_type, record_id, prefix) do
    case Map.fetch(@owner_fields, entity_type) do
      {:ok, owner_field} -> owned?(user_id, owner_field, entity_type, record_id, prefix)
      :error -> entity_type not in @child_types
    end
  end

  defp owned?(nil, _owner_field, _entity_type, _record_id, _prefix), do: false

  defp owned?(user_id, owner_field, entity_type, record_id, prefix) do
    case Latest.get(record_id, entity_type, prefix) do
      {:ok, record} -> Map.get(record.field_values, owner_field) == user_id
      _absent_or_invalid -> false
    end
  end
end

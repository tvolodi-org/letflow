defmodule Letflow.Modules.Exam.Authoring do
  @moduledoc """
  GH #2680 / REQ-510 slice 1: the exam module's own write surface for its ten authoring types
  (`exam`, `exam_section`, `exam_question_rule`, `exam_question_rule_tag`, `exam_manual_question`,
  `question`, `answer_option`, `question_tag`, `tag`, `category`).

  Domain side of `POST/PUT/DELETE /api/v1/modules/exam/authoring/...` (the routes, the body
  schemas and the response rendering are in `Letflow.Modules.Exam.Router`). Every write goes
  through `Letflow.Entities.Records.*_record/3` with the exam module's own Owner
  (`ManagedTypes.owner_for!/1`, the same as `Letflow.Modules.Exam.Session`). The manifest's
  `manages_entity_types` declares these ten types (GH #2680 slice 3), so the generic `/records`
  routes refuse them with `entity_type_managed`; this surface is the only writer that is left.

  `access/3` is the module counterpart of `Letflow.Entities.RecordAccess.write/3` WITHOUT its
  managed-type refusal: that function answers `:managed` for a stamped type, and this surface is
  the managing module's own path. It keeps the other three reads (per-user type access, active
  definition, restricted fields), so INV-2 parity with the generic route holds. Total and fail
  closed: a denied type, an absent definition or a failed read is the one `:hidden`.

  `create/2`, `update/2` and `delete/2` run `Letflow.Modules.Exam.AuthoringRules` (REQ-586 part A,
  `parent_id` of `category`/`question`; part B, the `question` lineage rules, with `preserve_keys` on update) in front of their one `Records` call and answer a refusal as
  `{:error, {:authoring_rule, reason}}`.

  The type list is a closed allow-list: any other type (a runtime type such as `session`, an
  unknown name) is `:not_authoring`, which the router answers with the constant 404.
  """

  alias Letflow.Entities.Definitions
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Query.FieldGrants
  alias Letflow.Entities.Records
  alias Letflow.Entities.TypeAccess
  alias Letflow.Modules.Exam
  alias Letflow.Modules.Exam.AuthoringRules
  alias Letflow.Entities.Record.Latest
  alias Letflow.Repo

  import Ecto.Query, only: [from: 2]

  @authoring_types [
    "exam",
    "exam_section",
    "exam_question_rule",
    "exam_question_rule_tag",
    "exam_manual_question",
    "question",
    "answer_option",
    "question_tag",
    "tag",
    "category"
  ]

  @type access :: :not_authoring | :hidden | {:open, MapSet.t(String.t())}

  @doc "The ten authoring entity types this surface writes."
  @spec authoring_types() :: [String.t()]
  def authoring_types, do: @authoring_types

  @doc """
  Decides what the caller may do with `entity_type`: `:not_authoring` (not one of
  `authoring_types/0`), `:hidden` (denied, no active definition, or a failed read), or
  `{:open, restricted}` with the caller's restricted field set.
  """
  @spec access(user_id :: String.t(), entity_type :: String.t(), prefix :: String.t()) :: access()
  def access(user_id, entity_type, prefix)
      when is_binary(user_id) and is_binary(entity_type) and is_binary(prefix) do
    if entity_type in @authoring_types do
      type_access = TypeAccess.authorized?(user_id, entity_type, prefix)
      definition = Definitions.get_active_definition_by_name(entity_type, prefix)
      restrictions = FieldGrants.load_restrictions(user_id, entity_type, prefix)

      decide(type_access, definition, restrictions)
    else
      :not_authoring
    end
  end

  def access(_user_id, _entity_type, _prefix), do: :not_authoring

  defp decide({:ok, :allowed}, {:ok, _definition}, {:ok, restricted}), do: {:open, restricted}
  defp decide(_type_access, _definition, _restrictions), do: :hidden

  @doc """
  Creates a record of an authoring type; `attrs` as `Records.create_record/3`. For `category` and
  `question` the `parent_id` tree rules of `AuthoringRules` run first (REQ-586 parts A and B).
  """
  @spec create(Records.create_attrs(), prefix :: String.t()) ::
          {:ok, Records.command_result()}
          | Records.command_error()
          | {:error, {:authoring_rule, AuthoringRules.reason()}}
  def create(%{entity_type: entity_type} = attrs, prefix) when entity_type in @authoring_types do
    with :ok <- AuthoringRules.check_write(entity_type, nil, attrs.field_values, prefix) do
      # scope-all: SEC-518-R1 (exam module, tenant-wide route; own-record system path)
      Records.create_record(attrs, prefix, exam_owner())
    end
  end

  @doc "Replaces the `field_values` of a record of an authoring type (`Records.update_record/3`)."
  @spec update(Records.update_attrs(), prefix :: String.t()) ::
          {:ok, Records.command_result()}
          | Records.command_error()
          | {:error, {:authoring_rule, AuthoringRules.reason()}}
  def update(%{entity_type: entity_type} = attrs, prefix) when entity_type in @authoring_types do
    with :ok <-
           AuthoringRules.check_write(
             entity_type,
             attrs.record_id,
             attrs.field_values,
             prefix,
             Map.get(attrs, :preserve_keys) || MapSet.new()
           ) do
      # scope-all: SEC-518-R1 (exam module, tenant-wide route; own-record system path)
      Records.update_record(attrs, prefix, exam_owner())
    end
  end

  @doc "Soft-deletes a record of an authoring type (`Records.delete_record/3`)."
  @spec delete(Records.delete_attrs(), prefix :: String.t()) ::
          {:ok, Records.command_result()}
          | Records.command_error()
          | {:error, {:authoring_rule, AuthoringRules.reason()}}
  def delete(%{entity_type: entity_type} = attrs, prefix) when entity_type in @authoring_types do
    with :ok <- AuthoringRules.check_delete(entity_type, attrs.record_id, prefix) do
      # scope-all: SEC-518-R1 (exam module, tenant-wide route; own-record system path)
      Records.delete_record(attrs, prefix, exam_owner())
    end
  end

  @doc """
  Creates an `exam_assignment` record with the exam module's own authority (REQ-582). The type is
  not an authoring type; the system path of the mix seed task and of `POST /assignments`.
  """
  @spec create_assignment(Records.create_attrs(), prefix :: String.t()) ::
          {:ok, Records.command_result()} | Records.command_error()
  def create_assignment(%{entity_type: "exam_assignment"} = attrs, prefix),
    # scope-all: REQ-582 seed task, own-record system path (no HTTP user)
    do: Records.create_record(attrs, prefix, exam_owner())

  @assignment_list_cap 500

  @doc """
  The tenant admin's assignment surface (T-3788, BP-EXAM-02): lists the non-deleted
  `exam_assignment` records of one exam, newest first, at most #{@assignment_list_cap} (the route
  says so with `truncated`). Withdrawn rows (`active` false) are listed too. Read under the tenant
  prefix only (INV-1).
  """
  @spec list_assignments(Ecto.UUID.t(), prefix :: String.t()) :: %{
          items: [Latest.t()],
          truncated: boolean()
        }
  def list_assignments(exam_id, prefix) when is_binary(exam_id) and is_binary(prefix) do
    rows =
      from(r in Latest,
        where:
          r.entity_type == "exam_assignment" and r.deleted == false and
            fragment("?->>'exam_id' = ?", r.field_values, ^exam_id),
        order_by: [desc: r.last_event_global_seq, desc: r.record_id],
        limit: ^(@assignment_list_cap + 1)
      )
      |> Repo.all(prefix: prefix)

    %{
      items: Enum.take(rows, @assignment_list_cap),
      truncated: length(rows) > @assignment_list_cap
    }
  end

  @doc "True when the tenant has a live (non-deleted) `exam` record with this id."
  @spec exam_exists?(Ecto.UUID.t(), prefix :: String.t()) :: boolean()
  def exam_exists?(exam_id, prefix) when is_binary(exam_id) and is_binary(prefix) do
    from(r in Latest,
      where: r.entity_type == "exam" and r.record_id == ^exam_id and r.deleted == false
    )
    |> Repo.exists?(prefix: prefix)
  end

  @doc """
  Access of the caller to the `exam_assignment` type (T-3788): the same three reads as `access/3`
  (per-user type access, active definition, restricted fields), `{:open, restricted}` or `:hidden`.
  """
  @spec assignment_access(user_id :: String.t(), prefix :: String.t()) ::
          :hidden | {:open, MapSet.t(String.t())}
  def assignment_access(user_id, prefix) when is_binary(user_id) and is_binary(prefix) do
    decide(
      TypeAccess.authorized?(user_id, "exam_assignment", prefix),
      Definitions.get_active_definition_by_name("exam_assignment", prefix),
      FieldGrants.load_restrictions(user_id, "exam_assignment", prefix)
    )
  end

  @doc """
  Creates an assignment unless an active twin (same exam, assignee type and assignee) exists
  (T-3788). The check and the insert run in one transaction under a per-tuple advisory lock, so two
  requests with different idempotency keys cannot both pass; the check is an exact, uncapped query.
  An identical retry (its idempotency key is already claimed) skips the refusal and goes to
  `Records`, which replays the original or refuses a key reuse. `{:error, :duplicate}` for a twin.
  """
  @spec create_assignment_unique(Records.create_attrs(), prefix :: String.t()) ::
          {:ok, Records.command_result()} | {:error, :duplicate} | Records.command_error()
  def create_assignment_unique(%{field_values: fields} = attrs, prefix) do
    lock_key = assignment_lock_key(fields, prefix)

    # A claimed key is a retry: `Records` replays the original (or refuses a key reuse). It runs
    # OUTSIDE the lock transaction, because its replay path rolls its own transaction back. The key
    # is read again AFTER the lock is held: a request that waited for the lock may find its own key
    # claimed by the twin that just committed, which is a replay and not a duplicate.
    if key_claimed?(attrs.idempotency_key, prefix) do
      create_assignment(attrs, prefix)
    else
      outcome =
        Repo.transaction(fn ->
          Repo.query!("SELECT pg_advisory_xact_lock(hashtext($1))", [lock_key])

          cond do
            key_claimed?(attrs.idempotency_key, prefix) -> :replay
            active_duplicate?(fields, prefix) -> :duplicate
            true -> create_assignment(attrs, prefix)
          end
        end)

      case outcome do
        {:ok, :duplicate} -> {:error, :duplicate}
        {:ok, :replay} -> create_assignment(attrs, prefix)
        {:ok, result} -> result
        {:error, _} = error -> error
      end
    end
  end

  @doc false
  @spec assignment_lock_key(map(), prefix :: String.t()) :: String.t()
  def assignment_lock_key(fields, prefix) do
    Enum.join(
      [
        prefix,
        "exam_assignment",
        fields["exam_id"],
        fields["assignee_type"],
        fields["assignee_id"]
      ],
      ":"
    )
  end

  defp key_claimed?(key, prefix) do
    from(i in "event_idempotency", where: i.idempotency_key == ^key)
    |> Repo.exists?(prefix: prefix)
  end

  @doc "True when an active assignment of the same exam, assignee type and assignee exists (uncapped)."
  @spec active_duplicate?(map(), prefix :: String.t()) :: boolean()
  def active_duplicate?(%{"exam_id" => exam_id} = fields, prefix) do
    assignee_id = fields["assignee_id"]

    from(r in Latest,
      where:
        r.entity_type == "exam_assignment" and r.deleted == false and
          fragment("?->>'exam_id' = ?", r.field_values, ^exam_id) and
          fragment("?->>'assignee_type' = ?", r.field_values, ^fields["assignee_type"]) and
          fragment("(?->>'active')::boolean IS TRUE", r.field_values) and
          fragment("?->>'assignee_id' IS NOT DISTINCT FROM ?::text", r.field_values, ^assignee_id)
    )
    |> Repo.exists?(prefix: prefix)
  end

  @doc """
  Withdraws an assignment: the record stays, `active` becomes false (the definition's rule: a
  withdrawn assignment is never deleted). Withdrawing a withdrawn one is a no-op `{:ok, record}`.
  `{:error, :not_found}` for an absent, deleted or other-type id.
  """
  @spec withdraw_assignment(Ecto.UUID.t(), actor_id :: String.t(), prefix :: String.t()) ::
          {:ok, Records.command_result()}
          | {:ok, :already_withdrawn, Latest.t()}
          | {:error, :not_found}
          | Records.command_error()
  def withdraw_assignment(record_id, actor_id, prefix) do
    row =
      from(r in Latest,
        where:
          r.entity_type == "exam_assignment" and r.record_id == ^record_id and r.deleted == false
      )
      |> Repo.one(prefix: prefix)

    case row do
      nil ->
        {:error, :not_found}

      %Latest{field_values: %{"active" => false}} = row ->
        {:ok, :already_withdrawn, row}

      %Latest{field_values: field_values} ->
        # scope-all: SEC-518-R1 (exam module, tenant-wide route; own-record system path)
        Records.update_record(
          %{
            entity_type: "exam_assignment",
            record_id: record_id,
            field_values: Map.put(field_values, "active", false),
            actor_id: actor_id,
            idempotency_key: Ecto.UUID.generate()
          },
          prefix,
          exam_owner()
        )
    end
  end

  # Built per call, never stored (as `Session.exam_owner/0`).
  @spec exam_owner() :: ManagedTypes.Owner.t()
  defp exam_owner, do: ManagedTypes.owner_for!(Exam)
end

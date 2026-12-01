defmodule Letflow.Entities.HandlerContext do
  @moduledoc """
  GH #2590 / REQ-501 R4a (design `lib/letflow/design/gh2590-req501-module-write-handlers.md`
  4.6): the value a module write handler receives as its second argument. Ids and names only.
  It carries NO authority, NO `repo`, NO `Owner` (F-4): every write goes through
  `Letflow.Entities.HandlerWrites.create/3`, which re-derives the `Owner` from `handler` on
  every call through `Letflow.Entities.ManagedTypes.owner_for_handler/2`.

  The struct is built only in `Letflow.Entities.HandlerWrites` (scan H2,
  `test/letflow/entities/handler_writes_callers_test.exs`).

  ## The handler contract (pinned by tests)

  A handler is `fun(multi, ctx, args)` returning `{:ok, multi}` or
  `{:error, :invalid_arguments | :not_permitted}` (T-3451: a registration that declares `outputs`
  may also return `{:ok, multi, outputs}`, a map by output name that a `module_call` step's
  `writes` picks from, `Letflow.Engine.ModuleOutputs`; the `module_writes` route discards it),
  registered in its module's manifest, resolved
  only by the Catalog and called only by the platform inside the step transaction. The context
  it receives is bound to that one call: `create/3` refuses a copy that differs in any field.

  REQ-901: a handler registered with `posts_ledger` may also return
  `{:error, {:refused, code}}`, where the closed platform list is `:record_version_conflict`
  and `:master_inactive`. Any other code, or this form without `posts_ledger`, is a
  `:handler_shape` contract violation. On HUMAN_TASK completion the platform releases the
  typed 409 code only after `Letflow.Ledger.Authority` accepts the completing subject for
  that handler's ledger registration: live credential, tenant-scoped roles and posting scope,
  never the request's role claims. A denial is the uniform `write_not_permitted` 403.
  When no posting legs are available, a scoped subject cannot prove posting scope and is
  denied. The response contains only `error` and `line_index`; the audit detail is
  `handler_refused`, the completion rolls back and the task stays pending. On a
  `{:dispatch, _}` origin this form is classified as `:handler_invalid_arguments`.

  T-3455 (decision 0094, amendment of 2026-11-30 on the module family, part A): a handler may read
  the SAVED completion values of a named earlier HUMAN_TASK of its OWN instance
  (`Letflow.Entities.HandlerWrites.completed_task_output/2`), cut to that task's declared form keys.
  It is the only way a person's value reaches a write on the `module_call` route: the definition's
  args carry NO person value (decision 0094 (b) stays), and what the handler reads is engine-owned
  data of the instance it runs in -- another instance's or another tenant's task is out of reach, and
  a task that is not completed yet answers nothing.

    1. The handler BUILDS Multi steps by calling `HandlerWrites.create/3` and does nothing
       else: it reads no table, holds no `repo`, never calls `Repo.transaction` or
       `Repo.rollback`, never rescues a database error, never starts a process or performs
       network or file I/O, never writes a table other than through `create/3`. Pure argument
       checking (returning `:invalid_arguments`) is its only logic. The scan H4 is a tripwire
       for this; the boundary is that the API hands the handler nothing dangerous.
    2. `create/3` is the ONLY writer. It builds the `StepSource` (with `handler`, which carries
       the next ordinal), derives the key and namespace, refuses a type outside the handler's
       registered targets (`:target_not_registered`) and a call with more than 49 `create`
       additions (`:too_many_writes`), applies the field restrictions of `subject_id`, and
       writes through `Letflow.Entities.Records.command_multi/3` with the Owner the platform
       built from the Catalog registration. A `:policy` step then re-reads the type's
       definition row under its sequence lock and requires `managed_by` to equal the
       registering module and the type to be unscoped.
    3. The handler receives resolved argument VALUES, never the instance variables map.
    4. Step names are assigned by `HandlerWrites`; a returned Multi containing a name outside
       the call's own `{:line, key, _}` range is a contract violation (`:handler_shape`).

  `origin` is `{:task, task_id}` on the HUMAN path (`{:dispatch, id}` is reserved for the
  service-task path); `subject_id` is the user whose field restrictions apply (the completer,
  equal to `actor_id` on the HUMAN path).

  `actor_id` says WHO did it and is never authority. On the service origin it is the platform
  sentinel, except on a `module_call` step that follows a human task (T-3457, decision 0094
  amendment B): there it is the person who completed that task, read from the saved task row,
  while `subject_id` and `activator_id` stay the signed activator.
  """

  @enforce_keys [
    :prefix,
    :instance_id,
    :origin,
    :node_id,
    :definition_id,
    :definition_version,
    :line_index,
    :actor_id,
    :subject_id,
    :activator_id,
    :handler
  ]
  # REQ-685: `credential` is the credential kind of the completing request (nil when absent); it
  # is not an enforced key, so every existing builder still compiles.
  defstruct [
    :credential,
    :prefix,
    :instance_id,
    :origin,
    :node_id,
    :definition_id,
    :definition_version,
    :line_index,
    :actor_id,
    :subject_id,
    :activator_id,
    :handler
  ]

  @type origin :: {:task, Ecto.UUID.t()} | {:dispatch, Ecto.UUID.t()}

  @type t :: %__MODULE__{
          prefix: String.t(),
          instance_id: Ecto.UUID.t(),
          origin: origin(),
          node_id: String.t(),
          definition_id: Ecto.UUID.t(),
          definition_version: String.t(),
          line_index: non_neg_integer(),
          actor_id: Ecto.UUID.t(),
          subject_id: Ecto.UUID.t(),
          activator_id: Ecto.UUID.t(),
          credential: atom() | nil,
          handler: %{module_id: String.t(), name: String.t(), targets: [String.t()]}
        }
end

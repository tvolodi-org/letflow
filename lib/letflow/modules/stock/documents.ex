defmodule Letflow.Modules.Stock.Documents do
  @moduledoc """
  REQ-712 / GH #3749 (assets B4 part 1): the stock document context. The one writer of the receipt
  header and line records of every kind (`Letflow.Modules.Stock.Documents.Kinds`: receipt, and since REQ-721 transfer,
  hand over and return; the receipt types are `stock_receipt` and `stock_receipt_line`) and of the versioned document
  (`Letflow.Documents`, decision 0056) behind them. REQ-725 adds the kind `opening` (header
  `stock_opening`, line `stock_opening_line`, per-line location, responsible and real receipt date, no event time);
  `check/2` (opening only) runs every line check and writes nothing. Public functions: `save/3`, `replace/4`,
  `discard/3`, `issue/4` (writes) and `fetch/3`, `list/2` (reads); posting, reversal and cancel live in
  `Letflow.Modules.Stock.Documents.Posting` (REQ-713). The tenant is the `prefix` argument
  and nothing else (INV-1); the router derives it from the token.

  ## Two stores, one writer

  Each save, replace, discard and issue is one `Repo.transaction`; a failed step calls `Repo.rollback/1`
  so nothing partial stays. Record writes use the stock module authority
  (`Letflow.Entities.ManagedTypes.owner_for!/1`), a fresh server idempotency key per write for
  record-level deduplication, and the default scope `:all` (only tenant-wide principals reach the
  routes, see `Letflow.Modules.Stock.Access`).  When the caller supplies an idempotency-key header
  on the create route (REQ-846), `save/4` uses a client key instead and tracks the binding in the
  per-tenant `stock_create_idempotency` table. The issue route (`issue/4`, `opts[:idempotency_key]`) and
  the post retry route (`Posting.post/4`) take the same header (REQ-847): a retry of the same request
  replays the document, see `Letflow.Modules.Stock.Documents.ActionIdempotency`.
  `document_id` on the header is the id of the versioned document, which never changes and carries the
  state: `draft`, `issued` or `cancelled` (the status of its live version), the gap-free number and the
  issued time. Nothing of that is stored on the header. The id on the routes is this document id.

  ## Rules

  * Save and replace check the shape only (`Letflow.Modules.Stock.Documents.Shape`); master data are
    checked at issue (`Letflow.Modules.Stock.Documents.Checks`), and the event-time window too.
  * A replace takes the full document and writes the full new field values: an omitted optional key is
    removed, a line left out is deleted (soft delete). The issuing org unit of the versioned document
    cannot change on a draft (`Letflow.Documents.edit_draft/4` keeps it): a body with another
    `org_unit_id` is `field_invalid`; discard the draft and create a new one. Assumption, owner may
    change at GATE B.
  * REQ-776: the commission of a write-off (form Z-6) is optional as a whole: the three header
    values and the rows of the child type `stock_writeoff_commission_member` are written with the
    document and a replace without the commission keys removes them. A write-off without a
    commission carries no commission key in its view.
  * Replace and discard lock the `documents` row (`FOR UPDATE`) first, the same lock
    `Letflow.Documents` takes, so concurrent replace, discard and issue serialise; a draft re-read under
    the lock decides `document_not_draft`.
  * Issue runs the checks first and calls `Letflow.Documents.issue/2` once, so a refused check takes no
    number. `{:error, :busy}` from it stays `:busy`. After issue replace and discard are refused.
    REQ-713: before any number is taken the kind's process definition (`stock_receipt`, `stock_transfer`, ...) is made
    active with the request's activator (`{:error, :definition_not_active}` otherwise); after the
    issue committed one posting instance is started, and a failed start is NOT an error (the
    document stays issued; the retry route repairs it).
  * An opening's external reference pair (`external_ref_system`, `external_ref_id`) may be held by one
    live opening header only: save and replace check it in their transaction after a transaction-scoped
    advisory lock on the pair (`{:error, :external_ref_taken}`).
  * The view carries `posted_at`, `posted_by`, `entry_id`, `reversed_at`, `reversed_by` and
    `posting_check`; its `state` is `draft`, `issued`, `posted`, `reversed` or `cancelled`.
  * The clock of the event-time window is the app env `:stock_documents_clock` (a zero-arity function,
    default `DateTime.utc_now/0`); it exists only so a test can fix the time.

  REQ-854: `quick_count/4` creates AND issues a `quick_count` document (one line that sets the balance of one
  item at one place to the counted quantity) in one call; see its doc. `save/3` and `replace/4` refuse that kind
  `unknown_kind` (`Kinds.parse/2`).

  T-3453: `inspection/3` creates AND issues an `inspection` document (the damaged quantity of one issued
  receipt, per receipt line) in one call; the document posts nothing itself, but its issue starts the
  composite `stock_receive_inspect` (T-3096), which posts the inspected receipt.

  Errors: `{:error, :not_found}`, `{:error, :document_not_draft}`, `{:error, :busy}`,
  `{:error, :internal}` or `{:error, {reason, extras}}` (a 422, `reason` a string, `extras` a map with
  the fixed keys `"field"` and `"line_no"`).
  """

  import Ecto.Query, only: [from: 2]

  require Logger

  alias Letflow.ApprovalRules
  alias Letflow.Documents
  alias Letflow.Documents.Document
  alias Letflow.Documents.DocumentType
  alias Letflow.Documents.DocumentVersion
  alias Letflow.Engine.Task
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Ledger
  alias Letflow.Modules.Stock
  alias Letflow.Modules.Stock.ActorLabel
  alias Letflow.Modules.Stock.CountHold
  alias Letflow.Modules.Stock.Documents.ActionIdempotency
  alias Letflow.Modules.Stock.Documents.Checks
  alias Letflow.Modules.Stock.Documents.CreateIdempotency
  alias Letflow.Modules.Stock.Documents.InspectionShape
  alias Letflow.Modules.Stock.Documents.Kinds
  alias Letflow.Modules.Stock.Documents.OpeningChecks
  alias Letflow.Modules.Stock.Documents.Posting
  alias Letflow.Modules.Stock.Documents.QuickCountShape
  alias Letflow.Modules.Stock.Documents.Shape
  alias Letflow.Modules.Stock.PostingRules
  alias Letflow.Modules.Stock.StockWorkbookImport
  alias Letflow.Repo

  @states ~w(draft issued posted reversed cancelled)
  @status_atoms %{"draft" => :draft, "issued" => :issued, "cancelled" => :cancelled}
  @quick_count_definition "stock_quick_count"
  @quick_count_approve "approve"
  @default_limit 50
  @max_limit 100
  @list_keys ~w(kind state org_unit_id number limit cursor)
  @cursor ~r/\A([0-9]{1,18})\.([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\z/
  @limit ~r/\A[1-9][0-9]{0,2}\z/
  # The longest part of a document number a caller may search for.
  @number_max_chars 40

  @doc "The state names a list filter accepts."
  @spec states() :: [String.t()]
  def states, do: @states

  # REQ-836: only an opening balance can carry a negative quantity, and only on a tenant that allows
  # negative balances; the setting is read (tenant prefix only) just for that kind.
  defp parse(prefix, %{"kind" => "opening"} = body, :create),
    do: Kinds.parse(body, :create, PostingRules.negative_allowed?(prefix))

  defp parse(prefix, body, {:replace, "opening"} = mode),
    do: Kinds.parse(body, mode, PostingRules.negative_allowed?(prefix))

  defp parse(_prefix, body, mode), do: Kinds.parse(body, mode)

  # -- writes -------------------------------------------------------------------------------------

  @doc """
  Creates the versioned draft, the header and the lines from `body` (string keys). Returns the new
  document as `fetch/2` renders it.

  When `idempotency_key` is a namespaced client key (starts with `"client:"`), the create is
  idempotent: a second call with the same key and an equal body (key-order-insensitive) returns the
  current state of the existing document without writing; a second call with the same key and a
  different body returns `{:error, :idempotency_key_reuse}`. Two concurrent creates with the same
  key are serialised on a transaction-scoped advisory lock and produce exactly one document.

  A `nil` or server-minted `idempotency_key` (not starting with `"client:"`) keeps the original
  behaviour: every call creates a new draft.
  """
  @spec save(String.t(), map(), String.t(), String.t() | nil) :: {:ok, map()} | {:error, term()}
  def save(prefix, body, actor, idempotency_key \\ nil) when is_binary(prefix) do
    if is_binary(idempotency_key) and String.starts_with?(idempotency_key, "client:") do
      save_idempotent(prefix, body, actor, idempotency_key)
    else
      save_new(prefix, body, actor)
    end
  end

  defp save_new(prefix, body, actor) do
    with {:ok, doc} <- parse(prefix, body, :create) do
      spec = Kinds.get(doc.kind)

      tx(prefix, fn ->
        unit = doc.header["org_unit_id"]

        draft_attrs = %{
          type_key: spec.type_key,
          issuing_org_unit_id: unit,
          content: content(doc)
        }

        case Documents.create_draft(prefix, draft_attrs, actor) do
          {:ok, %{document: document}} -> write_new(prefix, spec, document.id, doc, actor)
          {:error, reason} -> Repo.rollback(draft_error(reason))
        end
      end)
    end
  end

  # Idempotent create: advisory lock → lookup → same body replay or key-reuse refusal → create.
  defp save_idempotent(prefix, body, actor, key) do
    with {:ok, doc} <- parse(prefix, body, :create) do
      hash = body_hash(body)
      spec = Kinds.get(doc.kind)

      tx(prefix, fn ->
        # Serialise concurrent creates on the same key within this tenant.
        case Repo.query("SELECT pg_advisory_xact_lock(hashtext($1))", [key]) do
          {:ok, _} -> :ok
          {:error, reason} -> Repo.rollback(log_internal(reason))
        end

        case Repo.get(CreateIdempotency, key, prefix: prefix) do
          %CreateIdempotency{body_hash: ^hash, document_id: doc_id} ->
            # Same body: return current state without writing (deleted = 404 propagated).
            fetch!(prefix, doc_id)

          %CreateIdempotency{} ->
            # Different body for the same key: refuse.
            Repo.rollback(:idempotency_key_reuse)

          nil ->
            # First use of this key: create the document and record the binding.
            unit = doc.header["org_unit_id"]

            draft_attrs = %{
              type_key: spec.type_key,
              issuing_org_unit_id: unit,
              content: content(doc)
            }

            document_id =
              case Documents.create_draft(prefix, draft_attrs, actor) do
                {:ok, %{document: document}} -> document.id
                {:error, reason} -> Repo.rollback(draft_error(reason))
              end

            result = write_new(prefix, spec, document_id, doc, actor)

            %CreateIdempotency{}
            |> CreateIdempotency.changeset(%{
              key: key,
              document_id: result.id,
              body_hash: hash
            })
            |> Repo.insert!(prefix: prefix)

            result
        end
      end)
    end
  end

  @doc "Replaces the whole draft `id` with `body`; see the moduledoc."
  @spec replace(String.t(), term(), map(), String.t()) :: {:ok, map()} | {:error, term()}
  def replace(prefix, id, body, actor) when is_binary(prefix) do
    with {:ok, id} <- cast(id),
         {:ok, current} <- fetch(prefix, id),
         :ok <- draft?(current),
         {:ok, doc} <- parse(prefix, body, {:replace, current.kind}),
         :ok <- same_unit(current, doc) do
      tx(prefix, fn ->
        lock!(prefix, id)
        locked = fetch!(prefix, id)
        if locked.state != "draft", do: Repo.rollback(:document_not_draft)

        spec = Kinds.get(doc.kind)
        ref_free!(prefix, spec, id, doc)
        write_header!(prefix, spec, :update, locked.header_id, id, doc, actor)
        write_lines!(prefix, spec, locked, doc, actor)
        write_members!(prefix, spec, locked.header_id, doc, actor)

        case Documents.edit_draft(prefix, id, content(doc), actor) do
          {:ok, _version} -> :ok
          {:error, reason} -> Repo.rollback(draft_error(reason))
        end

        fetch!(prefix, id)
      end)
    end
  end

  @doc """
  REQ-854 / GH #4564: the quick count. `body` is the flat map `QuickCountShape` parses. Order of refusals:
  the shape (422), the read authority (`opts[:authorized]` nil: `{:error, :not_found}`, the unknown-document
  answer, before any master is looked at), the master checks (`Checks.quick_count/3`, 422), the kind's
  document type presence and process definition made active with `opts[:activator]`
  (`{:error, :definition_not_active}` otherwise), then in ONE
  transaction: the formal
  count rule (`CountHold`, 422 `count_in_progress` with `held_by` the order number), the book quantity of
  the key read through `Ledger.balances/4` with `opts[:authorized]` (nil: `{:error, :not_found}`, the
  unknown-document answer; a balance of another unit is `unit_not_valid`; a negative book is
  counted like any other, decision 0090: book -2 counted 3 posts +5), the draft, the header and the
  line (`book_quantity`, `difference` = counted minus book) and the issue. Nothing is stored and no number is
  taken by any refusal. After the commit one `stock_quick_count` instance is started unless the difference
  is zero (then the document reads `confirmed`: no instance, no ledger entry). `opts[:operator]` (REQ-912,
  the old Qoimeks address only) is stored as the output variable `operator` of the count's submit task.
  `opts[:record_zero]` (the old address only) instead starts a zero-difference count whose counted
  quantity is zero, so the old server's empty-shelf count is stored as a real reversible movement.
  `opts[:self_approve]` (`:oidc`, T-2410: the interactive route) lets the system approve the counter's own
  count at once when the tenant's count switch is OFF (see `self_approve_count/5`).
  Returns the issued document as `fetch/3` renders it.
  """
  @spec quick_count(String.t(), term(), String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def quick_count(prefix, body, actor, opts \\ []) when is_binary(prefix) do
    spec = Kinds.get("quick_count")
    authorized = Keyword.get(opts, :authorized)

    with {:ok, doc} <- QuickCountShape.parse(body),
         :ok <- authorized_read(authorized),
         :ok <- Checks.quick_count(prefix, doc.header, hd(doc.lines)),
         :ok <- activate(prefix, spec, Keyword.get(opts, :activator)),
         {:ok, id} <- quick_count_tx(prefix, spec, doc, actor, authorized),
         :ok <- start_and_self_approve(prefix, id, actor, opts) do
      fetch(prefix, id, authorized)
    end
  end

  # The count is issued: start its posting unless it is equal to the book, then (T-2410, D-164) let the
  # system approve it when the tenant's count switch is OFF. `record_zero` is the old address's parity
  # exception: an empty-shelf count of zero is a stored movement, not the confirmed shortcut.
  defp start_and_self_approve(prefix, id, actor, opts) do
    view = fetch!(prefix, id)
    record_zero = Keyword.get(opts, :record_zero, false) and view.state == "confirmed"

    if view.state == "confirmed" and not record_zero do
      :ok
    else
      started = start_posting(prefix, id, actor, submit_output(opts), record_zero)
      self_approve_count(prefix, id, actor, started, Keyword.get(opts, :self_approve))
    end
  end

  # T-2410 (D-164): with the tenant's count rule `stock_quick_count` / `approve` stored OFF, the system
  # completes the approve task of the counter's OWN count in the same call (credential
  # `:system_self_approval`, the actor stays the counter; the engine audits `task.self_approved`). Only
  # for the document this call just made, so an older issued count, another user's count and a count made
  # while the rule is ON stay pending for an administrator. `opts[:self_approve]` is `:oidc`: set by the
  # route for an interactive caller only; absent for every other caller (API token, old address).
  # The engine re-reads the switch under the task lock; a switch turned ON in between refuses with
  # `separation_of_duties` and the count simply stays pending. A refusal of the approval itself (stale,
  # frozen place, balance in other rows, negative book...) cancels the issued count, as at the old address,
  # and is answered as the same closed code the approval gives; nothing stays pending.
  # With an approval route on the module (T-5067) the engine refuses the system's completion before any
  # write (`approval_route_interactive_only`): the count stays pending for the stages of the route.
  defp self_approve_count(prefix, id, actor, :ok, :oidc) do
    if ApprovalRules.four_eyes_off?(prefix, @quick_count_definition, @quick_count_approve) do
      case Posting.self_approve_count(prefix, id, actor) do
        :ok ->
          :ok

        {:error, :no_pending_task} ->
          :ok

        {:error, :separation_of_duties} ->
          :ok

        # T-5067: a route is set for the module: the count waits for its stages.
        {:error, :approval_route_interactive_only} ->
          :ok

        {:error, reason} ->
          cancel_refused_count(prefix, id, actor)
          {:error, approval_refusal(reason)}
      end
    else
      :ok
    end
  end

  defp self_approve_count(_prefix, _id, _actor, _started, _credential), do: :ok

  defp cancel_refused_count(prefix, id, actor) do
    body = %{"reason" => "refused at the self-approval of the count"}
    _ = Posting.cancel(prefix, id, body, actor, fn p, i -> fetch(p, i) end)
    :ok
  end

  defp approval_refusal({:entity_write_refused_detailed, _index, _code, wire, _details})
       when is_binary(wire),
       do: {wire, %{}}

  defp approval_refusal({:instance_execution_error, _type, _affected}),
    do: {"posting_failed", %{}}

  defp approval_refusal(_other), do: :internal

  # REQ-912: the typed operator name of the old Qoimeks address is stored as the output variable
  # `operator` of the count's submit task (the only caller that passes `opts[:operator]`).
  defp submit_output(opts) do
    case Keyword.get(opts, :operator) do
      name when is_binary(name) -> %{"operator" => name}
      _none -> %{}
    end
  end

  defp authorized_read(nil), do: {:error, :not_found}
  defp authorized_read(_authorized), do: :ok

  @doc """
  T-3453 (owner D-222 option B): creates AND issues the inspection document of one receipt. `body` is
  the map `InspectionShape` parses. Order of refusals: the shape (422), the document type present
  (`{:error, :definition_not_active}` on a pack installed before it), then in ONE transaction under the
  row lock of the receipt's document: `receipt_not_found` (an unknown id, another tenant's id and a
  document of another kind are this one answer), `receipt_not_issued` (a draft, cancelled or reversed
  receipt; a posted one is still issued), `receipt_already_inspected` (one live inspection per receipt,
  so a receipt line has one damaged number; cancel it to write another) and the line checks
  (`Checks.inspection/2` against the receipt's issued content). A refusal stores nothing and takes no
  number. The inspection posts nothing itself: its issue starts the composite `stock_receive_inspect`
  (T-3096), whose `receipt` child posts the inspected receipt and whose `writeoff` child posts the
  write-off of the damage (prepared when the damaged total is over zero, approved by another person
  when it is over one). A receipt that is ALREADY posted starts no composite (it would post it a
  second time): the reason is logged and the inspection stays issued.
  """
  @spec inspection(String.t(), term(), String.t()) :: {:ok, map()} | {:error, term()}
  def inspection(prefix, body, actor) when is_binary(prefix) do
    spec = Kinds.get("inspection")

    with {:ok, parsed} <- InspectionShape.parse(body),
         :ok <- activate(prefix, spec, nil),
         {:ok, {id, receipt_id, receipt_version_no}} <-
           inspection_tx(prefix, spec, parsed, actor) do
      # T-3096: the inspection's own issue starts the composite `stock_receive_inspect` (the Kinds
      # row names it): it posts the receipt and, when there is damage, the write-off.
      start_composite(prefix, receipt_id, receipt_version_no, id, actor)
      fetch(prefix, id)
    end
  end

  # When the composite does NOT start (a receipt that is already posted, a tenant whose composite
  # is not active): the inspection stays issued, the receipt is not posted. The reason is a
  # tag only and no document of the tenant is written (INV-4); the only write this check may
  # make is the activation of a stock-stamped draft definition, which `ensure_composite_active/2`
  # does before the receipt is read.
  defp start_composite(prefix, receipt_id, receipt_version_no, inspection_id, actor) do
    result =
      with :ok <- Posting.ensure_composite_active(prefix, nil),
           {:ok, receipt_view} <- fetch(prefix, receipt_id),
           # T-3096: the composite posts the receipt with its own `receipt` child. A receipt that is
           # already posted is left alone: the composite would post it a second time.
           :ok <- if(receipt_view.state == "posted", do: {:error, :already_posted}, else: :ok),
           %{} = receipt_issued <- Posting.issued_version(prefix, receipt_id, receipt_version_no),
           %{} = inspection_issued <- Posting.issued(prefix, inspection_id),
           {:ok, vars} <-
             Posting.composite_variables(
               receipt_view,
               receipt_issued,
               inspection_id,
               inspection_issued
             ) do
        Posting.start_composite(
          prefix,
          vars,
          inspection_issued.version_id,
          inspection_id,
          actor,
          receipt_view.org_unit_id
        )
      else
        nil -> {:error, :not_issued}
        {:error, reason} -> {:error, reason}
        other -> {:error, other}
      end

    case result do
      {:ok, _instance_id} ->
        :ok

      {:error, reason} ->
        Logger.warning("stock composite not started: #{inspect(reason)}")
        :error
    end
  end

  defp inspection_tx(prefix, spec, parsed, actor) do
    receipt_id = parsed.receipt_document_id

    tx(prefix, fn ->
      receipt = lock_receipt!(prefix, receipt_id)

      if inspected?(prefix, spec, receipt_id),
        do: Repo.rollback({"receipt_already_inspected", %{}})

      lines =
        case Checks.inspection(receipt.content["lines"], parsed.lines) do
          {:ok, lines} -> lines
          {:error, refusal} -> Repo.rollback(refusal)
        end

      header = %{
        "org_unit_id" => receipt.org_unit_id,
        "receipt_document_id" => receipt_id,
        "receipt_version_no" => receipt.version_no
      }

      header = if parsed.note, do: Map.put(header, "note", parsed.note), else: header
      # an absent lot of the receipt line stays absent
      lines = Enum.map(lines, &Map.reject(&1, fn {_key, value} -> is_nil(value) end))
      doc = %{kind: spec.kind, header: header, lines: lines}

      draft_attrs = %{
        type_key: spec.type_key,
        issuing_org_unit_id: receipt.org_unit_id,
        content: content(doc)
      }

      document_id =
        case Documents.create_draft(prefix, draft_attrs, actor) do
          {:ok, %{document: document}} -> document.id
          {:error, reason} -> Repo.rollback(draft_error(reason))
        end

      write_new(prefix, spec, document_id, doc, actor)

      case issue_once(prefix, document_id, actor) do
        {:ok, _issued} -> {document_id, receipt_id, receipt.version_no}
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  # The `documents` row lock is the one cancel and the other writers take, so the state read below
  # cannot change before this transaction ends, and two inspections of one receipt serialise.
  defp lock_receipt!(prefix, id) do
    type_key = Kinds.get("receipt").type_key

    query =
      from(d in Document, where: d.id == ^id and d.type_key == ^type_key, lock: "FOR UPDATE")

    with %Document{} <- Repo.one(query, prefix: prefix),
         {:ok, view} <- fetch(prefix, id) do
      issued = if view.state in ["issued", "posted"], do: Posting.issued(prefix, id)

      case issued do
        %{content: content, version_no: version_no} ->
          %{content: content, version_no: version_no, org_unit_id: view.org_unit_id}

        nil ->
          Repo.rollback({"receipt_not_issued", %{}})
      end
    else
      _none -> Repo.rollback({"receipt_not_found", %{}})
    end
  end

  # Is there an inspection of the receipt whose document is still issued (not cancelled)?
  defp inspected?(prefix, spec, receipt_id) do
    query =
      from(r in Latest,
        join: v in DocumentVersion,
        on: fragment("?->>'document_id' = ?::text", r.field_values, v.document_id),
        where:
          r.entity_type == ^spec.type_key and not r.deleted and v.status == :issued and
            fragment("?->>'receipt_document_id' = ?", r.field_values, ^receipt_id)
      )

    Repo.exists?(query, prefix: prefix)
  end

  @doc """
  REQ-885 / GH #4606: load a checked Qoimeks-layout balances workbook as a stock_quick_count
  document. `authorized` is the tenant-wide ledger read authorization; `unit` is the org_unit_id;
  `bytes` are the xlsx body; `file_name` is the workbook name (1–255 chars, default "workbook.xlsx").

  Order: parse (422), no ledger auth (404), definition not active or its document type absent (409), then in one transaction:
  re-check the bytes (422 on parse/check errors), no changes → 200 `{applied: false, changes: 0,
  remarks: [...]}`, too many changes (> `max_lines` seam) → 422 `too_many_changes`, count order
  blocking a key → 422 `count_in_progress`, otherwise create+issue the document → 201 response
  `{document_id, number, lines, remarks, approve_task_id}`.
  """
  @spec workbook_apply(map(), String.t(), binary(), String.t(), String.t(), keyword()) ::
          {:ok, map()} | {:error, term()}
  def workbook_apply(authorized, unit, bytes, file_name, actor, opts \\ [])
      when is_map(authorized) do
    with {:ok, _parsed} <- StockWorkbookImport.parse(bytes),
         :ok <- authorized_read(authorized) do
      spec = Kinds.get("quick_count")

      with :ok <- activate(authorized.prefix, spec, Keyword.get(opts, :activator)) do
        workbook_apply_tx(authorized, unit, bytes, file_name, spec, actor)
      end
    end
  end

  defp workbook_apply_tx(authorized, unit, bytes, file_name, spec, actor) do
    prefix = authorized.prefix

    result =
      tx(prefix, fn ->
        case StockWorkbookImport.check_for_apply(authorized, unit, bytes) do
          {:error, reason} when is_atom(reason) ->
            Repo.rollback(reason)

          {:ok, %{answer: answer, parsed: parsed, enriched: enriched}} ->
            changes = answer["changes"]

            cond do
              changes == [] ->
                {:no_changes,
                 %{
                   "applied" => false,
                   "changes" => 0,
                   "remarks" => answer["remarks"]
                 }}

              answer["too_many_changes"] ->
                Repo.rollback({"too_many_changes", %{}})

              true ->
                keys =
                  Enum.map(enriched, fn c ->
                    %{"org_unit" => unit, "location" => c.location_id}
                  end)

                case CountHold.check_keys(prefix, keys) do
                  {:held, number} ->
                    Repo.rollback({"count_in_progress", %{"held_by" => number}})

                  :ok ->
                    doc = build_workbook_doc(unit, file_name, parsed, answer, enriched)

                    draft_attrs = %{
                      type_key: spec.type_key,
                      issuing_org_unit_id: unit,
                      content: content(doc)
                    }

                    document_id =
                      case Documents.create_draft(prefix, draft_attrs, actor) do
                        {:ok, %{document: document}} -> document.id
                        {:error, reason} -> Repo.rollback(draft_error(reason))
                      end

                    write_new(prefix, spec, document_id, doc, actor)

                    case issue_once(prefix, document_id, actor) do
                      {:ok, _issued} -> {:created, document_id, answer["remarks"]}
                      {:error, reason} -> Repo.rollback(reason)
                    end
                end
            end
        end
      end)

    case result do
      {:ok, {:no_changes, answer}} ->
        {:ok, answer}

      {:ok, {:created, id, remarks}} ->
        view = fetch!(prefix, id)
        unless view.state == "confirmed", do: start_posting(prefix, id, actor)
        task_id = pending_approve_task_id(prefix, id)

        {:ok,
         %{
           "document_id" => id,
           "number" => view.number,
           "lines" => length(view.lines),
           "remarks" => remarks,
           "approve_task_id" => task_id
         }}

      {:error, {reason, extras}} ->
        {:error, {reason, extras}}

      {:error, reason} when is_atom(reason) ->
        {:error, reason}
    end
  end

  @workbook_import_limit 50

  @doc """
  REQ-886 / GH #4605: the last #{@workbook_import_limit} workbook loads (stock_quick_count
  documents from `workbook_apply/6`), newest first. `authorized` must be a tenant-wide ledger
  read principal; a scoped reader gets `{:error, :not_found}`. Each item carries:
  `document_id, number, created_at, created_by, file_name, sheet, lines, remarks_count,
  state, reversal_pending`.
  """
  @spec workbook_imports(String.t(), map()) :: {:ok, [map()]} | {:error, :not_found}
  def workbook_imports(prefix, authorized) do
    with :ok <- authorized_read(authorized) do
      spec = Kinds.get("quick_count")
      doc_type = Repo.get(DocumentType, spec.type_key, prefix: prefix)

      rows =
        Repo.all(
          from(d in Document,
            join: v in DocumentVersion,
            on: v.document_id == d.id and v.status in [:draft, :issued, :cancelled],
            where: d.type_key == ^spec.type_key,
            where: fragment("?->'workbook_ext'->>'source' = 'workbook'", v.content),
            order_by: [desc: d.inserted_at, desc: d.id],
            limit: @workbook_import_limit,
            select: %{
              id: d.id,
              inserted_at: d.inserted_at,
              number: d.number,
              period: d.period,
              version_status: v.status,
              issued_by: v.issued_by,
              content: v.content
            }
          ),
          prefix: prefix
        )

      ids = Enum.map(rows, & &1.id)
      marks_map = Posting.marks(prefix, ids)
      reversal_set = workbook_pending_reverses(prefix, ids)

      # Header records carry the header_id used to count lines.
      header_fvs =
        if ids == [] do
          %{}
        else
          Repo.all(
            from(r in Latest,
              where:
                r.entity_type == ^spec.type_key and not r.deleted and
                  fragment(
                    "?->>'document_id' = ANY(?)",
                    r.field_values,
                    type(^ids, {:array, :string})
                  ),
              select: {fragment("?->>'document_id'", r.field_values), r.record_id}
            ),
            prefix: prefix
          )
          |> Map.new()
        end

      header_ids = Map.values(header_fvs)

      line_counts =
        if header_ids == [] do
          %{}
        else
          Repo.all(
            from(r in Latest,
              where:
                r.entity_type == ^spec.line_type and not r.deleted and
                  fragment(
                    "?->>'header_id' = ANY(?)",
                    r.field_values,
                    type(^header_ids, {:array, :string})
                  ),
              group_by: fragment("?->>'header_id'", r.field_values),
              select: {fragment("?->>'header_id'", r.field_values), count(r.record_id)}
            ),
            prefix: prefix
          )
          |> Map.new()
        end

      user_labels = ActorLabel.labels(prefix, Enum.map(rows, & &1.issued_by))

      result =
        Enum.map(rows, fn row ->
          marks = Map.get(marks_map, row.id, %{})
          state = workbook_import_state(row.version_status, marks)
          header_id = Map.get(header_fvs, row.id)
          line_count = if header_id, do: Map.get(line_counts, header_id, 0), else: 0
          ext = get_in(row.content, ["workbook_ext"]) || %{}

          number =
            if row.number && doc_type,
              do: Letflow.Documents.number_label(doc_type, row.number, row.period)

          %{
            document_id: row.id,
            number: number,
            created_at: row.inserted_at |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
            created_by: row.issued_by,
            created_by_label: Map.get(user_labels, row.issued_by),
            file_name: ext["file_name"],
            sheet: ext["sheet"],
            lines: line_count,
            remarks_count: ext["remarks_count"],
            state: state,
            reversal_pending: row.id in reversal_set
          }
        end)

      {:ok, result}
    end
  end

  defp workbook_import_state(:cancelled, _marks), do: "cancelled"

  defp workbook_import_state(:issued, marks) do
    cond do
      Map.has_key?(marks, "reversed") -> "reversed"
      Map.has_key?(marks, "posted") -> "posted"
      true -> "issued"
    end
  end

  defp workbook_import_state(:draft, _marks), do: "draft"

  defp workbook_pending_reverses(_prefix, []), do: MapSet.new()

  defp workbook_pending_reverses(prefix, ids) do
    all_def_ids =
      (Kinds.definition_names() ++ ["stock_reversal", "stock_quick_count"])
      |> Enum.uniq()
      |> Enum.flat_map(fn name ->
        Repo.all(
          from(d in Letflow.Definitions.ProcessDefinition,
            where: d.name == ^name,
            select: d.id
          ),
          prefix: prefix
        ) ++ Letflow.Definitions.Bindings.ids_for(prefix, name)
      end)
      |> Enum.uniq()

    if all_def_ids == [] do
      MapSet.new()
    else
      Repo.all(
        from(t in Task,
          join: p in InstanceProjection,
          on: p.instance_id == t.instance_id,
          where:
            t.status == :pending and t.node_id == "reverse" and
              p.status == :active and
              p.definition_id in ^all_def_ids and
              fragment(
                "?->>'document_id' = ANY(?)",
                p.variables,
                type(^ids, {:array, :string})
              ),
          select: fragment("?->>'document_id'", p.variables),
          distinct: true
        ),
        prefix: prefix
      )
      |> MapSet.new()
    end
  end

  @doc """
  REQ-886 / GH #4605: cancel or start the reversal of a workbook load.

  Validates reason from `body["reason"]` first (422 `reason_required` / `reason_too_long`).
  Then finds the document: an unknown id, a non-workbook-load and another tenant's document
  are all `{:error, :not_found}`. Then:
  - already cancelled or reversed → `{:error, :import_already_cancelled}`
  - reversal already pending → `{:error, :reversal_pending}`
  - issued (awaiting approval) → cancel via `Posting.cancel/5` → `{:ok, %{action: "cancelled", lines: N}}`
  - posted → start reversal via `Posting.reverse/6` → `{:ok, %{action: "reverse_pending", lines: N}}`

  The other refusals of `Posting.reverse/6` pass through unchanged.
  """
  @spec workbook_cancel(String.t(), term(), term(), String.t(), map(), term(), fun()) ::
          {:ok, map()} | {:error, term()}
  def workbook_cancel(prefix, raw_id, body, actor_id, authorized, activator, fetch) do
    reason = if is_map(body), do: Map.get(body, "reason")

    with {:ok, _reason} <- Documents.validate_cancel_reason(reason),
         {:ok, id} <- cast(raw_id),
         :ok <- check_workbook_load(prefix, id) do
      pending = Posting.pending(prefix, id)

      case fetch.(prefix, id) do
        {:error, _} ->
          {:error, :not_found}

        {:ok, view} ->
          cond do
            view.state in ["cancelled", "reversed"] ->
              {:error, :import_already_cancelled}

            pending.reverse ->
              {:error, :reversal_pending}

            view.state == "issued" ->
              with {:ok, final_view} <-
                     Posting.cancel(prefix, id, body, actor_id, fetch) do
                {:ok, %{action: "cancelled", lines: length(final_view.lines)}}
              end

            view.state == "posted" ->
              reason = Map.get(body, "reason")
              reverse_body = %{"reason_code" => "other", "reason_text" => reason}
              who = %{actor_id: actor_id, activator: activator}

              with {:ok, _final_view} <-
                     Posting.reverse(prefix, id, reverse_body, who, authorized, fetch) do
                {:ok, %{action: "reverse_pending", lines: length(view.lines)}}
              end

            true ->
              {:error, :not_found}
          end
      end
    end
  end

  # Checks that `id` names a live stock_quick_count document with source "workbook".
  # Returns :ok or {:error, :not_found}.
  defp check_workbook_load(prefix, id) do
    result =
      Repo.one(
        from(d in Document,
          join: v in DocumentVersion,
          on: v.document_id == d.id and v.status in [:draft, :issued, :cancelled],
          where: d.id == ^id and d.type_key == "stock_quick_count",
          where: fragment("?->'workbook_ext'->>'source' = 'workbook'", v.content),
          select: 1,
          limit: 1
        ),
        prefix: prefix
      )

    if result == 1, do: :ok, else: {:error, :not_found}
  end

  defp build_workbook_doc(unit, file_name, parsed, answer, enriched) do
    # Only entity-schema-valid fields go in header and lines (stock_quick_count enforces
    # additionalProperties: false). The workbook-specific fields go in :workbook_ext which
    # the content/1 function stores in the content JSONB under "workbook_ext".
    header = %{
      "org_unit_id" => unit,
      "reason_code" => "other",
      "reason_text" => "Записать остатки из файла"
    }

    lines =
      enriched
      |> Enum.with_index(1)
      |> Enum.map(fn {c, n} ->
        %{
          "line_no" => n,
          "location_id" => c.location_id,
          "catalog_item_id" => c.catalog_item_id,
          "catalog_uom_id" => c.catalog_uom_id,
          "counted_quantity" => c.counted_quantity,
          "book_quantity" => c.book_quantity,
          "difference" => c.difference
        }
      end)

    # Workbook-specific metadata stored in content JSONB (outside entity records).
    # This includes per-line reason_code / reason_text too.
    workbook_ext = %{
      "source" => "workbook",
      "file_name" => file_name,
      "sheet" => parsed.sheet,
      "rows_read" => parsed.rows_read,
      "remarks_count" => length(answer["remarks"]),
      "line_reason" => %{
        "reason_code" => "other",
        "reason_text" => "Записать остатки из файла"
      }
    }

    %{kind: "quick_count", header: header, lines: lines, workbook_ext: workbook_ext}
  end

  defp pending_approve_task_id(prefix, document_id) do
    Repo.one(
      from(t in Task,
        join: p in InstanceProjection,
        on: p.instance_id == t.instance_id,
        where:
          t.status == :pending and t.node_id == "approve" and
            fragment("?->>'document_id' = ?", p.variables, ^document_id),
        order_by: [asc: t.inserted_at],
        limit: 1,
        select: t.id
      ),
      prefix: prefix
    )
  end

  defp quick_count_tx(prefix, spec, doc, actor, authorized) do
    unit = doc.header["org_unit_id"]
    [line] = doc.lines

    tx(prefix, fn ->
      case CountHold.check(prefix, unit, line["location_id"]) do
        :ok -> :ok
        {:held, number} -> Repo.rollback({"count_in_progress", %{"held_by" => number}})
      end

      book = book_quantity(authorized, unit, line)
      other_rows_refusal!(authorized, unit, line, book)
      doc = with_book!(doc, book)

      draft_attrs = %{
        type_key: spec.type_key,
        issuing_org_unit_id: unit,
        content: content(doc)
      }

      document_id =
        case Documents.create_draft(prefix, draft_attrs, actor) do
          {:ok, %{document: document}} -> document.id
          {:error, reason} -> Repo.rollback(draft_error(reason))
        end

      write_new(prefix, spec, document_id, doc, actor)

      case issue_once(prefix, document_id, actor) do
        {:ok, _issued} -> document_id
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  # The balance of the exact key (an absent responsible or lot is the empty slot). No row is 0.
  defp book_quantity(authorized, unit, line) do
    filters = %{
      "sku" => line["catalog_item_id"],
      "location" => line["location_id"],
      "org_unit" => unit,
      "responsible" => line["responsible_id"] || "",
      "lot" => line["catalog_lot_id"] || ""
    }

    case Ledger.balances(authorized, {:posting_seq, :latest}, filters, %{limit: 10}) do
      {:ok, %{rows: [], next_cursor: nil}} ->
        Decimal.new(0)

      {:ok, %{rows: [row], next_cursor: nil}} ->
        if row.unit_ref == line["catalog_uom_id"],
          do: row.quantity,
          else: {:refuse, "unit_not_valid"}

      _unreadable ->
        {:refuse, "ledger_read_failed"}
    end
  end

  # GH T-2286 / REQ-854: the count must leave the item/place total equal to the counted number. The
  # ledger is append-only and keyed (item, place, org unit, responsible, lot), so a key count with
  # stock of the same item, place, org unit and lot under ANOTHER responsible would add a parallel row
  # (total = old + counted). Such a count is refused `balance_in_other_rows`; the count sheet is the tool.
  defp other_rows_refusal!(_authorized, _unit, _line, {:refuse, _reason}), do: :ok

  defp other_rows_refusal!(authorized, unit, line, book) do
    filters = %{
      "sku" => line["catalog_item_id"],
      "location" => line["location_id"],
      "org_unit" => unit,
      "lot" => line["catalog_lot_id"] || ""
    }

    own = if Decimal.eq?(to_decimal(book), 0), do: 0, else: 1

    case Ledger.balances(authorized, {:posting_seq, :latest}, filters, %{limit: 10, nonzero: true}) do
      {:ok, %{rows: rows, next_cursor: nil}} when length(rows) <= own ->
        :ok

      _more_or_unreadable ->
        Repo.rollback({"balance_in_other_rows", %{}})
    end
  end

  defp with_book!(_doc, {:refuse, reason}), do: Repo.rollback({reason, %{}})

  defp with_book!(doc, book) do
    book = to_decimal(book)

    [line] = doc.lines
    difference = Decimal.sub(Decimal.new(line["counted_quantity"]), book)

    line =
      line
      |> Map.put("book_quantity", QuickCountShape.decimal_text(book))
      |> Map.put("difference", QuickCountShape.decimal_text(difference))

    %{doc | lines: [line]}
  end

  defp to_decimal(%Decimal{} = d), do: d
  defp to_decimal(text) when is_binary(text), do: Decimal.new(text)

  @opening_line_fields [
    {"location_id", :location_id},
    {"responsible_id", :responsible_id},
    {"catalog_item_id", :catalog_item_id},
    {"catalog_uom_id", :catalog_uom_id},
    {"catalog_lot_id", :catalog_lot_id},
    {"quantity", :quantity},
    {"received_on", :received_on},
    {"unit_price", :unit_price},
    {"line_value", :line_value},
    {"external_ref_system", :external_ref_system},
    {"external_ref_id", :external_ref_id}
  ]

  @doc """
  REQ-727 / GH #3773: creates or replaces ONE line of the draft opening document `document_id` (the xlsx
  import path). `line` is a parsed line (string keys, `OpeningShape.parse/2` output; its `line_no` is
  ignored). The line is found by its `external_ref_system` / `external_ref_id` pair within the document:
  none is a new line with the next `line_no`, one whose stored values equal `line` writes nothing.
  Under the document row lock, with the draft re-read; the versioned draft content is rebuilt from
  the header and all lines (the content a PUT would store). Returns
  `{:ok, {line_id, :created | :updated | :unchanged}}`, `{:error, :document_not_draft | :lines_count |
  :not_found | :busy | :internal}`.
  """
  @spec upsert_opening_line(String.t(), String.t(), map(), String.t()) ::
          {:ok, {String.t(), :created | :updated | :unchanged}} | {:error, term()}
  def upsert_opening_line(prefix, document_id, line, actor) when is_binary(prefix) do
    tx(prefix, fn ->
      lock!(prefix, document_id)
      locked = fetch!(prefix, document_id)
      if locked.kind != "opening", do: Repo.rollback(:not_found)
      if locked.state != "draft", do: Repo.rollback(:document_not_draft)

      spec = Kinds.get("opening")
      pair = {line["external_ref_system"], line["external_ref_id"]}
      existing = Enum.find(locked.lines, &({&1.external_ref_system, &1.external_ref_id} == pair))

      case existing do
        nil -> create_opening_line!(prefix, spec, locked, line, actor)
        old -> update_opening_line!(prefix, spec, locked, old, line, actor)
      end
    end)
  end

  defp create_opening_line!(prefix, spec, locked, line, actor) do
    if length(locked.lines) >= Shape.max_lines(), do: Repo.rollback(:lines_count)

    new = Map.put(line, "line_no", length(locked.lines) + 1)
    line_id = create_line!(prefix, spec, locked.header_id, locked.org_unit_id, new, actor)

    refresh_opening_content!(
      prefix,
      locked,
      Enum.map(locked.lines, &stored_line/1) ++ [new],
      actor
    )

    {line_id, :created}
  end

  defp update_opening_line!(prefix, spec, locked, old, line, actor) do
    new = Map.put(line, "line_no", old.line_no)

    if stored_line(old) == new do
      {old.line_id, :unchanged}
    else
      update_line!(prefix, spec, old.line_id, locked.header_id, locked.org_unit_id, new, actor)

      lines =
        Enum.map(locked.lines, fn l ->
          if l.line_id == old.line_id, do: new, else: stored_line(l)
        end)

      refresh_opening_content!(prefix, locked, lines, actor)
      {old.line_id, :updated}
    end
  end

  # The stored line as the shape check returns it (string keys, absent optional keys dropped).
  defp stored_line(view) do
    base = Map.new(@opening_line_fields, fn {key, atom} -> {key, Map.get(view, atom)} end)
    base |> Map.put("line_no", view.line_no) |> Map.reject(fn {_k, v} -> is_nil(v) end)
  end

  defp refresh_opening_content!(prefix, locked, lines, actor) do
    header =
      %{
        "kind" => "opening",
        "org_unit_id" => locked.org_unit_id,
        "note" => locked.note,
        "external_ref_system" => locked.external_ref_system,
        "external_ref_id" => locked.external_ref_id,
        "lines" => Enum.map(lines, &Map.delete(&1, "line_no"))
      }
      |> Map.reject(fn {_k, v} -> is_nil(v) end)

    case parse(prefix, header, {:replace, "opening"}) do
      {:ok, doc} ->
        case Documents.edit_draft(prefix, locked.id, content(doc), actor) do
          {:ok, _version} -> :ok
          {:error, reason} -> Repo.rollback(draft_error(reason))
        end

      # REQ-836: the new line mixes signs with the document (decision 0090 section 4).
      {:error, {"quantity_invalid", _extras}} ->
        Repo.rollback(:quantity_invalid)

      {:error, reason} ->
        Repo.rollback(log_internal(reason))
    end
  end

  @doc "Discards draft `id`: the versioned draft is discarded, the header and lines are soft-deleted."
  @spec discard(String.t(), term(), String.t()) :: :ok | {:error, term()}
  def discard(prefix, id, actor) when is_binary(prefix) do
    with {:ok, id} <- cast(id),
         {:ok, current} <- fetch(prefix, id),
         :ok <- draft?(current) do
      result =
        tx(prefix, fn ->
          lock!(prefix, id)
          locked = fetch!(prefix, id)
          if locked.state != "draft", do: Repo.rollback(:document_not_draft)

          case Documents.discard_draft(prefix, id, actor) do
            {:ok, _version} -> :ok
            {:error, reason} -> Repo.rollback(draft_error(reason))
          end

          spec = Kinds.get(locked.kind)
          Enum.each(locked.lines, &delete!(prefix, spec.line_type, &1.line_id, actor))

          Enum.each(member_rows(prefix, spec, locked.header_id), fn {id, _fv} ->
            delete!(prefix, spec.member_type, id, actor)
          end)

          delete!(prefix, spec.type_key, locked.header_id, actor)
          :ok
        end)

      with {:ok, :ok} <- result, do: :ok
    end
  end

  @doc """
  Runs the event-time and master checks of draft `id`, makes the kind's process definition
  active (`opts[:activator]`, the request's activator), then issues it once and starts its posting
  instance. A refused check or a definition that cannot be activated issues nothing and takes no
  number. Returns the issued document (`opts[:authorized]` is the ledger read authorization for
  `posting_check`).

  `opts[:idempotency_key]` (REQ-847, the stored `client:stock_issue:<actor>:<K>` key, see
  `Letflow.Modules.Stock.Documents.ActionIdempotency`) makes a retry of the same issue return the
  document as it is now: no second number, no second posting instance. The same key on another
  document is `{:error, :idempotency_key_reuse}`; a refused issue binds nothing.
  """
  @spec issue(String.t(), term(), String.t(), keyword()) :: {:ok, map()} | {:error, term()}
  def issue(prefix, id, actor, opts \\ []) when is_binary(prefix) do
    ActionIdempotency.run(
      prefix,
      Keyword.get(opts, :idempotency_key),
      id,
      fn -> fetch(prefix, id, Keyword.get(opts, :authorized)) end,
      fn -> issue_new(prefix, id, actor, opts) end
    )
  end

  defp issue_new(prefix, id, actor, opts) do
    with {:ok, id} <- cast(id),
         {:ok, view} <- fetch(prefix, id),
         :ok <- draft?(view),
         :ok <- issue_checks(prefix, view),
         :ok <- activate(prefix, Kinds.get(view.kind), Keyword.get(opts, :activator)),
         {:ok, _issued} <- issue_once(prefix, id, actor) do
      # T-3096: a receipt flagged `inspection` starts NO posting instance of its own: the composite
      # `stock_receive_inspect` posts it with its own `receipt` child, after the inspection.
      unless inspection_flagged?(prefix, id), do: start_posting(prefix, id, actor)
      fetch(prefix, id, Keyword.get(opts, :authorized))
    end
  end

  @doc """
  T-3580: the checks the issue would run on draft `id`, run alone (POST BY VOICE: the intent route
  reports a refusal before it asks anything). Writes nothing, takes no number and starts no process.
  `:ok` or the issue's own `{:error, reason}`.
  """
  @spec issue_check(String.t(), term()) :: :ok | {:error, term()}
  def issue_check(prefix, id) when is_binary(prefix) do
    with {:ok, id} <- cast(id),
         {:ok, view} <- fetch(prefix, id),
         :ok <- draft?(view) do
      issue_checks(prefix, view)
    end
  end

  # T-3096: the receipt carries the flag in its own issued header, so the decision is made once,
  # at issue, and the document says why it is not posted.
  defp inspection_flagged?(prefix, id) do
    case Posting.issued(prefix, id) do
      %{content: %{"header" => %{"inspection" => true}}} -> true
      _other -> false
    end
  end

  # The receipt and the two-sided kinds stop at their first failure (REQ-712/REQ-714/REQ-721). The
  # opening runs every line check (`OpeningChecks`) and stops at the first failing line in line order.
  defp issue_checks(prefix, %{kind: "opening"} = view) do
    with {:ok, today} <- today() do
      case prefix |> OpeningChecks.check_all(view, today) |> OpeningChecks.first_failure() do
        :ok -> :ok
        {reason, line_no} -> {:error, {reason, %{"line_no" => line_no}}}
      end
    end
  end

  defp issue_checks(prefix, view) do
    with :ok <- Checks.event_time(view.event_time, now()),
         :ok <- Checks.received_on(Map.get(view, :received_on), view.event_time) do
      Checks.masters(prefix, view)
    end
  end

  defp today, do: Checks.event_day(DateTime.to_iso8601(now()))

  @doc """
  The result of every line check of the opening draft `id`: `{:ok, %{ok: boolean, lines: [%{line_no,
  reasons}]}}`. Writes nothing, takes no lock and no number. Other kinds are `unknown_kind` (422), an
  issued or cancelled document `:document_not_draft`.
  """
  @spec check(String.t(), term()) :: {:ok, map()} | {:error, term()}
  def check(prefix, id) when is_binary(prefix) do
    with {:ok, id} <- cast(id),
         {:ok, view} <- fetch(prefix, id),
         :ok <- opening?(view),
         :ok <- draft?(view),
         {:ok, today} <- today() do
      lines = OpeningChecks.check_all(prefix, view, today)
      {:ok, %{ok: Enum.all?(lines, &(&1.reasons == [])), lines: lines}}
    end
  end

  defp opening?(%{kind: "opening"}), do: :ok
  defp opening?(_view), do: {:error, {"unknown_kind", %{}}}

  defp activate(prefix, spec, activator) do
    # A pre-quick-count install upgraded in place has the process definition but no document type.
    # Refuse before activating anything: the documented repair is a module reinstall (QA only).
    if Repo.get(DocumentType, spec.type_key, prefix: prefix) do
      activate_definition(prefix, spec.definition, activator)
    else
      {:error, :definition_not_active}
    end
  end

  # A kind without a process (the inspection) has nothing to activate.
  defp activate_definition(_prefix, nil, _activator), do: :ok

  defp activate_definition(prefix, name, activator) do
    case Posting.ensure_active(prefix, name, activator) do
      :ok -> :ok
      :error -> {:error, :definition_not_active}
    end
  end

  # A failed start after the issue committed is not an error: the number is spent (gap-free
  # numbering) and the retry route `post` starts the posting.
  defp start_posting(prefix, id, actor, submit_output \\ %{}, record_zero \\ false) do
    with {:ok, view} <- fetch(prefix, id),
         %{} = version <- Posting.issued(prefix, id),
         {:ok, _instance} <-
           Posting.start_post(
             prefix,
             if(record_zero, do: Map.put(view, :record_zero, true), else: view),
             version,
             actor,
             submit_output
           ) do
      :ok
    else
      other ->
        Logger.warning("stock posting not started after issue: #{inspect(start_tag(other))}")
        :error
    end
  end

  defp start_tag({:error, reason}), do: reason
  defp start_tag(other), do: other

  defp issue_once(prefix, id, actor) do
    case Documents.issue(prefix, %{document_id: id, actor_id: actor}) do
      {:ok, issued} -> {:ok, issued}
      {:error, :busy} -> {:error, :busy}
      {:error, :no_draft} -> {:error, :document_not_draft}
      {:error, :not_found} -> {:error, :not_found}
      {:error, reason} -> internal(reason)
    end
  end

  # -- write helpers ------------------------------------------------------------------------------

  defp write_new(prefix, spec, document_id, doc, actor) do
    ref_free!(prefix, spec, document_id, doc)
    header_id = write_header!(prefix, spec, :create, nil, document_id, doc, actor)

    for line <- doc.lines do
      create_line!(prefix, spec, header_id, doc.header["org_unit_id"], line, actor)
    end

    write_members!(prefix, spec, header_id, doc, actor)

    fetch!(prefix, document_id)
  end

  defp write_header!(prefix, spec, :create, _record_id, document_id, doc, actor) do
    attrs = %{
      entity_type: spec.type_key,
      field_values: header_values(doc, document_id),
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (stock module, header type scoped by org_unit_id; own-record system path)
    case Records.create_record(attrs, prefix, ManagedTypes.owner_for!(Stock)) do
      {:ok, %{record: record}} -> record.record_id
      {:error, reason} -> Repo.rollback(record_error(reason))
    end
  end

  defp write_header!(prefix, spec, :update, record_id, document_id, doc, actor) do
    attrs = %{
      entity_type: spec.type_key,
      record_id: record_id,
      field_values: header_values(doc, document_id),
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (stock module, header type scoped by org_unit_id; own-record system path)
    case Records.update_record(attrs, prefix, ManagedTypes.owner_for!(Stock)) do
      {:ok, _} -> record_id
      {:error, reason} -> Repo.rollback(record_error(reason))
    end
  end

  defp create_line!(prefix, spec, header_id, unit, line, actor) do
    attrs = %{
      entity_type: spec.line_type,
      field_values: line_values(line, header_id, unit),
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (stock module, line type scoped by org_unit_id; own-record system path)
    case Records.create_record(attrs, prefix, ManagedTypes.owner_for!(Stock)) do
      {:ok, %{record: record}} -> record.record_id
      {:error, reason} -> Repo.rollback(record_error(reason))
    end
  end

  defp update_line!(prefix, spec, line_id, header_id, unit, line, actor) do
    attrs = %{
      entity_type: spec.line_type,
      record_id: line_id,
      field_values: line_values(line, header_id, unit),
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (stock module, line type scoped by org_unit_id; own-record system path)
    case Records.update_record(attrs, prefix, ManagedTypes.owner_for!(Stock)) do
      {:ok, _} -> line_id
      {:error, reason} -> Repo.rollback(record_error(reason))
    end
  end

  defp delete!(prefix, type, record_id, actor) do
    attrs = %{
      entity_type: type,
      record_id: record_id,
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (stock module, own-record system path of a managed type)
    case Records.delete_record(attrs, prefix, ManagedTypes.owner_for!(Stock)) do
      {:ok, _} -> :ok
      {:error, reason} -> Repo.rollback(record_error(reason))
    end
  end

  # REQ-776: the rows of the commission of a write-off, one per member. They are the child type
  # `stock_writeoff_commission_member`, scoped by the header's org unit like the header itself.
  defp member_rows(prefix, spec, header_id) do
    case Map.get(spec, :member_type) do
      nil ->
        []

      type ->
        query =
          from(r in Latest,
            where:
              r.entity_type == ^type and not r.deleted and
                fragment("?->>'header_id' = ?", r.field_values, ^header_id),
            select: {r.record_id, r.field_values}
          )

        Repo.all(query, prefix: prefix)
    end
  end

  # REQ-776: a whole-document replace of the commission: the rows of the old commission go, the
  # rows of the new one come (a write-off without a commission keeps none).
  defp write_members!(prefix, spec, header_id, doc, actor) do
    for {id, _fv} <- member_rows(prefix, spec, header_id) do
      delete!(prefix, spec.member_type, id, actor)
    end

    unit = doc.header["org_unit_id"]

    for member <- Map.get(doc.header, "commission_member_ids", []) do
      create_member!(prefix, spec, header_id, unit, member, actor)
    end

    :ok
  end

  defp create_member!(prefix, spec, header_id, unit, employee_id, actor) do
    attrs = %{
      entity_type: spec.member_type,
      field_values: %{
        "header_id" => header_id,
        "employee_id" => employee_id,
        "org_unit_id" => unit
      },
      actor_id: actor,
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (stock module, own-record system path of a managed type)
    case Records.create_record(attrs, prefix, ManagedTypes.owner_for!(Stock)) do
      {:ok, %{record: record}} -> record.record_id
      {:error, reason} -> Repo.rollback(record_error(reason))
    end
  end

  # Line `n` of the new document updates existing line `n`, or is created; lines beyond the new
  # count are deleted. The header's org unit never changes on a draft (checked before).
  defp write_lines!(prefix, spec, locked, doc, actor) do
    existing = Map.new(locked.lines, &{&1.line_no, &1})
    count = length(doc.lines)
    unit = doc.header["org_unit_id"]

    for line <- doc.lines do
      case Map.fetch(existing, line["line_no"]) do
        {:ok, old} -> update_line!(prefix, spec, old.line_id, locked.header_id, unit, line, actor)
        :error -> create_line!(prefix, spec, locked.header_id, unit, line, actor)
      end
    end

    for old <- locked.lines, old.line_no > count do
      delete!(prefix, spec.line_type, old.line_id, actor)
    end

    :ok
  end

  # REQ-725: the external reference pair of an opening header may be held by one live opening header.
  # Two saves of the same pair serialise on a transaction-scoped advisory lock (a bound parameter,
  # the tenant prefix in the text), then the live headers are searched. A table constraint cannot do
  # this: soft-deleted rows would keep the pair taken.
  defp ref_free!(prefix, %{kind: "opening"} = kind, document_id, doc) do
    with system when is_binary(system) <- doc.header["external_ref_system"],
         ref when is_binary(ref) <- doc.header["external_ref_id"] do
      lock_text = "stock_opening_ref:" <> prefix <> ":" <> system <> ":" <> ref

      case Repo.query("SELECT pg_advisory_xact_lock(hashtext($1))", [lock_text]) do
        {:ok, _result} -> :ok
        {:error, reason} -> Repo.rollback(log_internal(reason))
      end

      taken? =
        Repo.exists?(
          from(r in Latest,
            where:
              r.entity_type == ^kind.type_key and not r.deleted and
                fragment("?->>'external_ref_system' = ?", r.field_values, ^system) and
                fragment("?->>'external_ref_id' = ?", r.field_values, ^ref) and
                fragment("?->>'document_id' <> ?", r.field_values, ^document_id)
          ),
          prefix: prefix
        )

      if taken?, do: Repo.rollback(:external_ref_taken), else: :ok
    else
      _no_pair -> :ok
    end
  end

  defp ref_free!(_prefix, _kind, _document_id, _doc), do: :ok

  defp header_values(doc, document_id) do
    # T-3096: a kind's FLAGS (the receipt's `inspection`) are routing switches of the issue, not
    # fields of the record: the entity definitions enforce `additionalProperties: false`, and a
    # flag is not a fact of the stock it receives. The flag is kept in the versioned content of the
    # document (the issue path reads it from there). The REQ-885 workbook metadata is the same case.
    doc.header
    |> drop_flags(doc.kind)
    |> drop_member_keys(doc.kind)
    |> Map.put("document_id", document_id)
  end

  defp drop_flags(header, kind), do: Enum.reduce(Kinds.flags(kind), header, &Map.delete(&2, &1))

  # REQ-776: the member list of the commission is not a field of the header record either: its
  # members are the rows of the child type `stock_writeoff_commission_member` (`write_members!/5`).
  defp drop_member_keys(header, kind),
    do: Enum.reduce(Kinds.member_keys(kind), header, &Map.delete(&2, &1))

  defp line_values(line, header_id, unit) do
    line |> Map.put("header_id", header_id) |> Map.put("org_unit_id", unit)
  end

  # The versioned content: the saved header and lines, optional keys absent when not given.
  defp content(doc) do
    base = %{
      "kind" => doc.kind,
      "header" => doc.header,
      "lines" => doc.lines
    }

    # REQ-885: workbook-load documents carry extra metadata in the content (not in entity
    # records, which enforce additionalProperties: false). The header workbook fields and the
    # per-line reason fields are stored here and are available to posting and audit.
    case Map.fetch(doc, :workbook_ext) do
      {:ok, ext} -> Map.put(base, "workbook_ext", ext)
      :error -> base
    end
  end

  defp same_unit(current, doc) do
    if current.org_unit_id == doc.header["org_unit_id"],
      do: :ok,
      else: {:error, {"field_invalid", %{"field" => "org_unit_id"}}}
  end

  defp draft?(%{state: "draft"}), do: :ok
  defp draft?(_view), do: {:error, :document_not_draft}

  defp lock!(prefix, id) do
    case Repo.one(from(d in Document, where: d.id == ^id, lock: "FOR UPDATE"), prefix: prefix) do
      nil -> Repo.rollback(:not_found)
      document -> document
    end
  end

  # REQ-774: a save or replace of 1000 lines writes one record per line in this one transaction and can
  # run past the 15 s default of the connection pool; the bound is raised for document writes only.
  @tx_timeout_ms 120_000

  defp tx(_prefix, fun) do
    Repo.transaction(fun, timeout: @tx_timeout_ms)
  rescue
    error in Postgrex.Error ->
      case error.postgres do
        %{code: code} when code in [:lock_not_available, :query_canceled] -> {:error, :busy}
        _other -> reraise error, __STACKTRACE__
      end
  end

  defp draft_error(reason) when reason in [:org_unit_not_found, :org_unit_required],
    do: {"org_unit_invalid", %{}}

  # An older tenant pack may have the process but not its document type yet.
  defp draft_error(:type_not_found), do: :definition_not_active
  defp draft_error(:not_found), do: :not_found
  defp draft_error(:no_draft), do: :document_not_draft
  defp draft_error(:busy), do: :busy
  defp draft_error(reason), do: log_internal(reason)

  defp record_error(reason), do: log_internal(reason)

  defp internal(reason), do: {:error, log_internal(reason)}

  defp log_internal(reason) do
    tag = if is_tuple(reason) and tuple_size(reason) > 0, do: elem(reason, 0), else: reason
    Logger.warning("stock document write refused: #{inspect(tag)}")
    :internal
  end

  # -- reads --------------------------------------------------------------------------------------

  @doc """
  The document `id` with its header and lines, or `{:error, :not_found}` (a malformed id, an unknown
  id, a discarded draft and another tenant's id are all that one answer).
  """
  @spec fetch(String.t(), term(), term()) :: {:ok, map()} | {:error, :not_found}
  def fetch(prefix, id, authorized \\ nil) when is_binary(prefix) do
    with {:ok, id} <- cast(id),
         %Document{} = document <- Repo.get(Document, id, prefix: prefix),
         %{} = spec <- Kinds.by_type_key(document.type_key),
         %DocumentVersion{} = version <- live_version(prefix, id),
         {:ok, header} <- header(prefix, spec, id) do
      base = view(prefix, spec, document, version, header)
      {:ok, Map.merge(base, Posting.state_fields(prefix, base, authorized))}
    else
      _none -> {:error, :not_found}
    end
  end

  defp fetch!(prefix, id) do
    case fetch(prefix, id) do
      {:ok, view} -> view
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp live_version(prefix, id) do
    Repo.one(
      from(v in DocumentVersion,
        where: v.document_id == ^id and v.status in [:draft, :issued, :cancelled],
        order_by: [desc: v.version_no],
        limit: 1
      ),
      prefix: prefix
    )
  end

  defp header(prefix, spec, document_id) do
    query =
      from(r in Latest,
        where:
          r.entity_type == ^spec.type_key and not r.deleted and
            fragment("?->>'document_id' = ?", r.field_values, ^document_id),
        select: {r.record_id, r.field_values},
        limit: 1
      )

    case Repo.one(query, prefix: prefix) do
      nil -> :error
      {record_id, fv} -> {:ok, {record_id, fv}}
    end
  end

  defp lines(prefix, spec, header_id) do
    query =
      from(r in Latest,
        where:
          r.entity_type == ^spec.line_type and not r.deleted and
            fragment("?->>'header_id' = ?", r.field_values, ^header_id),
        select: {r.record_id, r.field_values}
      )

    prefix
    |> then(&Repo.all(query, prefix: &1))
    |> Enum.map(&line_view(spec.kind, &1))
    |> Enum.sort_by(& &1.line_no)
  end

  defp line_view("quick_count", {record_id, fv}) do
    %{
      line_id: record_id,
      line_no: fv["line_no"],
      location_id: fv["location_id"],
      responsible_id: fv["responsible_id"],
      catalog_item_id: fv["catalog_item_id"],
      catalog_uom_id: fv["catalog_uom_id"],
      catalog_lot_id: fv["catalog_lot_id"],
      counted_quantity: fv["counted_quantity"],
      book_quantity: fv["book_quantity"],
      difference: fv["difference"],
      reason_code: fv["reason_code"],
      reason_text: fv["reason_text"]
    }
  end

  defp line_view("opening", {record_id, fv}) do
    %{
      line_id: record_id,
      line_no: fv["line_no"],
      location_id: fv["location_id"],
      responsible_id: fv["responsible_id"],
      catalog_item_id: fv["catalog_item_id"],
      catalog_uom_id: fv["catalog_uom_id"],
      catalog_lot_id: fv["catalog_lot_id"],
      quantity: fv["quantity"],
      received_on: fv["received_on"],
      unit_price: fv["unit_price"],
      line_value: fv["line_value"],
      external_ref_system: fv["external_ref_system"],
      external_ref_id: fv["external_ref_id"]
    }
  end

  defp line_view("inspection", {record_id, fv}) do
    %{
      line_id: record_id,
      line_no: fv["line_no"],
      catalog_item_id: fv["catalog_item_id"],
      catalog_uom_id: fv["catalog_uom_id"],
      catalog_lot_id: fv["catalog_lot_id"],
      received_quantity: fv["received_quantity"],
      damaged_quantity: fv["damaged_quantity"]
    }
  end

  # REQ-778: an issue line also shows its VAT rate.
  defp line_view("issue", {record_id, fv}) do
    Map.put(line_view(nil, {record_id, fv}), :vat_rate, fv["vat_rate"])
  end

  defp line_view(_kind, {record_id, fv}) do
    %{
      line_id: record_id,
      line_no: fv["line_no"],
      catalog_item_id: fv["catalog_item_id"],
      catalog_uom_id: fv["catalog_uom_id"],
      catalog_lot_id: fv["catalog_lot_id"],
      quantity: fv["quantity"],
      unit_price: fv["unit_price"],
      line_value: fv["line_value"]
    }
  end

  # The keys of the header fields of the kind come from `Kinds.view_fields/2` (receipt: location,
  # responsible and counterparty; the two-sided kinds: the from and to fields).
  defp view(prefix, spec, document, version, {header_id, fv}) do
    ext = workbook_ext(version)

    spec
    |> Kinds.view_fields(fv)
    |> Map.merge(%{
      id: document.id,
      kind: spec.kind,
      state: state(version.status),
      number: number_label(prefix, spec, document),
      issued_at: iso(version.issued_at),
      header_id: header_id,
      lines: prefix |> lines(spec, header_id) |> with_line_reason(ext)
    })
    |> Map.merge(workbook_header(ext))
    |> Map.merge(member_view(prefix, spec, header_id))
    |> drop_commission(spec, fv)
  end

  # REQ-776: a write-off without a commission carries NO commission key in its view (not even a
  # nil one), so a write-off saved before the commission existed looks exactly as it did.
  # The chair decides: when one of the four keys is given, the chair is required (the shape
  # refuses the rest), so the chair is there exactly when there is a commission.
  defp drop_commission(view, spec, fv) do
    if Map.get(spec, :member_type) && is_nil(Map.get(fv, "commission_chair_id")) do
      Enum.reduce(Kinds.commission_atoms(spec.kind), view, &Map.delete(&2, &1))
    else
      view
    end
  end

  # REQ-776: the member list of the commission is not a field of the header record: it is read
  # from the rows of the child type, sorted (the order of the ids is not the order of the rows).
  defp member_view(prefix, spec, header_id) do
    case Map.get(spec, :member_type) do
      nil ->
        %{}

      _type ->
        ids =
          prefix
          |> member_rows(spec, header_id)
          |> Enum.map(fn {_id, fv} -> fv["employee_id"] end)
          |> Enum.reject(&is_nil/1)
          |> Enum.sort()

        %{commission_member_ids: ids}
    end
  end

  # REQ-885: a workbook-load quick count keeps `source`, `file_name`, `sheet`, `rows_read`,
  # `remarks_count` and the per-line reason in the content of its version (`workbook_ext`); the
  # entity records stay as REQ-854 declared them.
  defp workbook_ext(%{content: %{"workbook_ext" => ext}}) when is_map(ext), do: ext
  defp workbook_ext(_version), do: nil

  defp workbook_header(nil), do: %{}

  defp workbook_header(ext) do
    %{
      source: ext["source"],
      file_name: ext["file_name"],
      sheet: ext["sheet"],
      rows_read: ext["rows_read"],
      remarks_count: ext["remarks_count"]
    }
  end

  defp with_line_reason(lines, %{"line_reason" => %{} = reason}) do
    Enum.map(lines, fn line ->
      line
      |> Map.put(:reason_code, reason["reason_code"])
      |> Map.put(:reason_text, reason["reason_text"])
    end)
  end

  defp with_line_reason(lines, _ext), do: lines

  defp state(:draft), do: "draft"
  defp state(:issued), do: "issued"
  defp state(:cancelled), do: "cancelled"

  defp iso(nil), do: nil
  defp iso(%DateTime{} = at), do: at |> DateTime.truncate(:second) |> DateTime.to_iso8601()

  # Same label as `Letflow.Documents.number_label/3` (prefix, period for a yearly
  # scope, padded number); the type row is the source of prefix and pad.
  defp number_label(_prefix, _spec, %Document{number: nil}), do: nil

  defp number_label(prefix, spec, %Document{number: number, period: period}) do
    type = Repo.get!(DocumentType, spec.type_key, prefix: prefix)
    Letflow.Documents.number_label(type, number, period)
  end

  @doc """
  One page of documents, newest first. `params` is the string-keyed query map; the closed keys are
  `kind`, `state`, `org_unit_id`, `number`, `limit` and `cursor`. Returns `{:ok, %{rows: rows, next_cursor: text | nil}}`
  or `{:error, :invalid_filter}`. The cursor is plain text `"<unix microseconds>.<uuid>"` produced here
  and parsed with a strict pattern; it is unsigned (an honest replay, not a security boundary).

  The `number` key is a part of the number a reader sees (`Letflow.Documents.number_label/3`): 1..40
  characters after trimming, matched case-insensitively as a substring. A draft has no number yet and
  is never found by it. A text that is blank, longer, or holds a NUL byte is `invalid_filter`.
  """
  @spec list(String.t(), map()) :: {:ok, map()} | {:error, :invalid_filter}
  def list(prefix, params) when is_binary(prefix) and is_map(params) do
    with {:ok, filters} <- list_filters(params) do
      rows = Repo.all(list_query(filters), prefix: prefix)
      {page, rest} = Enum.split(rows, filters.limit)
      type_keys = page |> Enum.map(& &1.type_key) |> Enum.uniq()
      headers = Enum.reduce(type_keys, %{}, &Map.merge(&2, headers_for(prefix, &1, page)))
      states = Posting.states_for(prefix, Enum.map(page, &%{id: &1.id, state: state(&1.status)}))
      states = confirmed_quick_counts(prefix, page, states)
      types = document_types(prefix, type_keys)

      {:ok,
       %{
         rows: Enum.map(page, &row(&1, headers, Map.fetch!(types, &1.type_key), states)),
         next_cursor: if(rest != [], do: cursor_of(List.last(page)))
       }}
    end
  end

  # T-2356 / GH 4873: the list reads an issued quick count whose lines all have a zero difference as
  # `confirmed`, the same state the document screen derives (`Posting.state_fields/3`).
  defp confirmed_quick_counts(prefix, page, states) do
    qc = Kinds.get("quick_count")
    ids = for r <- page, r.type_key == qc.type_key, Map.fetch!(states, r.id) == "issued", do: r.id

    if ids == [] do
      states
    else
      headers =
        Repo.all(
          from(r in Latest,
            where:
              r.entity_type == ^qc.type_key and not r.deleted and
                fragment(
                  "?->>'document_id' = ANY(?)",
                  r.field_values,
                  type(^ids, {:array, :string})
                ),
            select: {r.record_id, fragment("?->>'document_id'", r.field_values)}
          ),
          prefix: prefix
        )

      by_header = Map.new(headers, fn {rid, doc_id} -> {rid, doc_id} end)

      diffs =
        Repo.all(
          from(r in Latest,
            where:
              r.entity_type == ^qc.line_type and not r.deleted and
                fragment(
                  "?->>'header_id' = ANY(?)",
                  r.field_values,
                  type(^Map.keys(by_header), {:array, :string})
                ),
            select:
              {fragment("?->>'header_id'", r.field_values),
               fragment("?->>'difference'", r.field_values)}
          ),
          prefix: prefix
        )
        |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))

      Enum.reduce(by_header, states, fn {rid, doc_id}, acc ->
        case Map.get(diffs, rid, []) do
          [] ->
            acc

          ds ->
            if Enum.all?(ds, &zero_difference?/1),
              do: Map.put(acc, doc_id, "confirmed"),
              else: acc
        end
      end)
    end
  end

  defp zero_difference?(d) when is_binary(d), do: Decimal.eq?(Decimal.new(d), 0)
  defp zero_difference?(_other), do: false

  defp document_types(_prefix, []), do: %{}

  defp document_types(prefix, type_keys) do
    prefix
    |> then(&Repo.all(from(t in DocumentType, where: t.key in ^type_keys), prefix: &1))
    |> Map.new(&{&1.key, &1})
  end

  defp list_filters(params) do
    with true <- Enum.all?(params, fn {k, v} -> k in @list_keys and is_binary(v) end),
         {:ok, kind} <- one_of(params, "kind", Kinds.kinds()),
         {:ok, state} <- one_of(params, "state", @states),
         {:ok, unit} <- unit_filter(params),
         {:ok, number} <- number_filter(params),
         {:ok, limit} <- limit_filter(params),
         {:ok, cursor} <- cursor_filter(params) do
      {:ok, %{kind: kind, state: state, unit: unit, number: number, limit: limit, cursor: cursor}}
    else
      _bad -> {:error, :invalid_filter}
    end
  end

  defp one_of(params, key, allowed) do
    case Map.fetch(params, key) do
      :error -> {:ok, nil}
      {:ok, value} -> if value in allowed, do: {:ok, value}, else: :error
    end
  end

  defp unit_filter(params) do
    case Map.fetch(params, "org_unit_id") do
      :error -> {:ok, nil}
      {:ok, value} -> Shape.uuid(value)
    end
  end

  # The part of the document number the caller searches for: 1..40 characters after trimming. A
  # search of blanks is no search, and a longer text is refused (`invalid_filter`). A NUL byte is
  # refused too: Postgres refuses a zero byte in a text value outright, and the query path has no
  # guard of its own (the body path has one, `Letflow.Api.Validation`).
  defp number_filter(params) do
    case Map.fetch(params, "number") do
      :error ->
        {:ok, nil}

      {:ok, text} ->
        trimmed = String.trim(text)

        if String.length(trimmed) in 1..@number_max_chars and not String.contains?(text, <<0>>),
          do: {:ok, trimmed},
          else: :error
    end
  end

  defp limit_filter(params) do
    case Map.fetch(params, "limit") do
      :error ->
        {:ok, @default_limit}

      {:ok, text} ->
        if Regex.match?(@limit, text) and String.to_integer(text) <= @max_limit,
          do: {:ok, String.to_integer(text)},
          else: :error
    end
  end

  defp cursor_filter(params) do
    with {:ok, text} <- Map.fetch(params, "cursor"),
         [_, micros, id] <- Regex.run(@cursor, text),
         {:ok, at} <- DateTime.from_unix(String.to_integer(micros), :microsecond) do
      {:ok, {at, id}}
    else
      :error -> if Map.has_key?(params, "cursor"), do: :error, else: {:ok, nil}
      _bad -> :error
    end
  end

  defp list_query(filters) do
    base =
      from(d in Document,
        as: :doc,
        join: v in DocumentVersion,
        on: v.document_id == d.id and v.status in [:draft, :issued, :cancelled],
        where: d.type_key in ^list_type_keys(filters.kind),
        order_by: [desc: d.inserted_at, desc: d.id],
        limit: ^(filters.limit + 1),
        select: %{
          id: d.id,
          type_key: d.type_key,
          inserted_at: d.inserted_at,
          number: d.number,
          period: d.period,
          org_unit_id: d.issuing_org_unit_id,
          status: v.status,
          issued_at: v.issued_at
        }
      )

    base
    |> filter_state(filters.state)
    |> filter_unit(filters.unit)
    |> filter_number(filters.number)
    |> filter_cursor(filters.cursor)
  end

  defp list_type_keys(nil), do: Kinds.type_keys()
  defp list_type_keys(kind), do: [Kinds.get(kind).type_key]

  defp filter_state(query, nil), do: query

  # Marks are `stock_posting_mark` rows matched on the text document id (both sides text: the
  # document id is a uuid column, cast with `::text`; the JSON side is text).
  defp filter_state(query, "issued") do
    from([_d, v] in query, where: v.status == :issued)
    |> where_mark("posted", false)
    |> where_mark("reversed", false)
  end

  defp filter_state(query, "posted") do
    from([_d, v] in query, where: v.status == :issued)
    |> where_mark("posted", true)
    |> where_mark("reversed", false)
  end

  defp filter_state(query, "reversed") do
    from([_d, v] in query, where: v.status == :issued) |> where_mark("reversed", true)
  end

  defp filter_state(query, state),
    do: from([_d, v] in query, where: v.status == ^Map.fetch!(@status_atoms, state))

  defp where_mark(query, mark, true), do: from(query, where: exists(mark_query(mark)))
  defp where_mark(query, mark, false), do: from(query, where: not exists(mark_query(mark)))

  defp mark_query(mark) do
    from(m in Latest,
      where:
        m.entity_type == "stock_posting_mark" and not m.deleted and
          fragment("?->>'document_id' = ?::text", m.field_values, parent_as(:doc).id) and
          fragment("?->>'mark' = ?", m.field_values, ^mark),
      select: 1
    )
  end

  defp filter_unit(query, nil), do: query
  defp filter_unit(query, unit), do: from([d] in query, where: d.issuing_org_unit_id == ^unit)

  # The number a reader sees is the label of the row (`Letflow.Documents.number_label/3`): the
  # prefix of the type, the period of a yearly numbering scope and the padded sequence number. The
  # label is built in SQL, because the page, the cursor and the limit are the query's; a draft has no
  # number yet, so its label is NULL and it is never found. The filter narrows the query of the
  # scope (the unit) and can only narrow it.
  defp filter_number(query, nil), do: query

  defp filter_number(query, text) do
    pattern = "%" <> escape_like(text) <> "%"

    from([d, _v] in query,
      join: t in DocumentType,
      on: t.key == d.type_key,
      where:
        ilike(
          fragment(
            "? || '-' || CASE WHEN ? = 'year' THEN ? || '-' ELSE '' END || lpad(?::text, ?, '0')",
            t.number_prefix,
            t.numbering_scope,
            d.period,
            d.number,
            t.number_pad
          ),
          ^pattern
        )
    )
  end

  # `%` and `_` are the wildcards of the pattern and `\` its escape character. The text of the
  # caller is a literal, so it is escaped here and the pattern is passed as a parameter.
  defp escape_like(text) do
    text
    |> String.replace("\\", "\\\\")
    |> String.replace("%", "\\%")
    |> String.replace("_", "\\_")
  end

  defp filter_cursor(query, nil), do: query

  defp filter_cursor(query, {at, id}) do
    from([d] in query,
      where: d.inserted_at < ^at or (d.inserted_at == ^at and d.id < type(^id, :binary_id))
    )
  end

  defp cursor_of(%{inserted_at: at, id: id}),
    do: Integer.to_string(DateTime.to_unix(at, :microsecond)) <> "." <> id

  # One query for the page: header text `document_id` against text ids (both sides text).
  defp headers_for(prefix, type_key, page) do
    case for(r <- page, r.type_key == type_key, do: r.id) do
      [] -> %{}
      ids -> headers_for(prefix, type_key, ids, :ids)
    end
  end

  defp headers_for(prefix, type_key, ids, :ids) do
    query =
      from(r in Latest,
        where:
          r.entity_type == ^type_key and not r.deleted and
            fragment("?->>'document_id' = ANY(?)", r.field_values, type(^ids, {:array, :string})),
        select: r.field_values
      )

    prefix |> then(&Repo.all(query, prefix: &1)) |> Map.new(&{&1["document_id"], &1})
  end

  defp row(r, headers, type, states) do
    number = if r.number, do: Letflow.Documents.number_label(type, r.number, r.period)

    %{
      id: r.id,
      kind: Kinds.by_type_key(r.type_key).kind,
      state: Map.fetch!(states, r.id),
      number: number,
      issued_at: iso(r.issued_at),
      org_unit_id: r.org_unit_id,
      event_time: get_in(headers, [r.id, "event_time"])
    }
  end

  # -- misc ---------------------------------------------------------------------------------------

  defp cast(id) when is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, :not_found}
    end
  end

  defp cast(_other), do: {:error, :not_found}

  defp now do
    case Application.get_env(:letflow, :stock_documents_clock) do
      fun when is_function(fun, 0) -> fun.()
      _default -> DateTime.utc_now()
    end
  end

  # Canonical body hash for idempotency comparison (REQ-846).  Produces the
  # same digest for maps with identical content regardless of key order or
  # surrounding whitespace, by recursively sorting map keys before JSON encoding.
  defp body_hash(body) do
    body
    |> canonical_json()
    |> :erlang.iolist_to_binary()
    |> then(&:crypto.hash(:sha256, &1))
    |> Base.encode16(case: :lower)
  end

  defp canonical_json(m) when is_map(m) do
    pairs =
      m
      |> Enum.sort_by(fn {k, _} -> k end)
      |> Enum.map(fn {k, v} -> [Jason.encode!(k), ":", canonical_json(v)] end)

    ["{", Enum.intersperse(pairs, ","), "}"]
  end

  defp canonical_json(list) when is_list(list) do
    ["[", list |> Enum.map(&canonical_json/1) |> Enum.intersperse(","), "]"]
  end

  defp canonical_json(nil), do: "null"
  defp canonical_json(true), do: "true"
  defp canonical_json(false), do: "false"
  defp canonical_json(n) when is_integer(n), do: Integer.to_string(n)
  defp canonical_json(n) when is_float(n), do: Jason.encode!(n)
  defp canonical_json(s) when is_binary(s), do: Jason.encode!(s)
end

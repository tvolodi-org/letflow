defmodule Letflow.Modules.Assets.Documents.Withdraw do
  @moduledoc """
  T-3663, the assets half of stage 1 of owner decision D-224 (the stock half is
  `Letflow.Modules.Stock.Documents.Posting.withdraw/5`, T-3459): the AUTHOR of a pending request to
  post an asset document takes it back before it is approved.

  The author is `instance_projections.started_by` of every pending posting instance of the document,
  read by the server and never taken from the request; nobody else may withdraw, an administrator
  included (the override is stage 2 and is not built: the refusal is `:not_request_author`). One
  transaction cancels the instance (`Letflow.Engine.cancel_instance/3`, the existing
  `INSTANCE_CANCELLED` event, no new event type), cancels the issued version
  (`Letflow.Documents.cancel/3`, audit row `document.cancelled`) and writes the audit row
  `task.withdrawn` (actor, task, instance, document, version, reason).

  Not covered, by design: a posted or reversed document (`:document_posted`: use a reversal), a
  pending reversal request, and a fixed-asset acquisition (the composite `assets_acquire` process):
  its pending state is answered `:request_not_pending`, because cancelling only its child would leave
  the parent waiting. The four-eyes comparison is not touched: a withdrawn request has no completed
  approval.

  Refusals: `:not_found`, `:reason_invalid`, `{:unprocessable, atom}`, `:document_not_issued`,
  `:document_posted`, `:request_not_pending`, `:not_request_author`, `:service_principal`, `:busy`,
  `:internal`.
  """

  import Ecto.Query, only: [from: 2]

  require Logger

  alias Letflow.Audit
  alias Letflow.Definitions.Bindings
  alias Letflow.Definitions.ProcessDefinition
  alias Letflow.Documents
  alias Letflow.Engine
  alias Letflow.Engine.Contention
  alias Letflow.Engine.Task
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Identity.ServicePrincipal
  alias Letflow.Identity.User
  alias Letflow.Modules.Assets.Documents.Kinds
  alias Letflow.Modules.Assets.Documents.Posting
  alias Letflow.Repo

  @acquire_definition "assets_acquire"
  @post_nodes ["post", "submit", "approve"]
  # 500 characters of any script fit; checked before any per-character work (INV-8).
  @reason_max_bytes 2_000

  @doc """
  The withdraw route's work. `body` is the decoded JSON map with `reason` (required, at most 500
  characters); `fetch` is `fn prefix, id -> {:ok, view} | {:error, term} end` (the document as the
  caller may read it).
  """
  @spec run(String.t(), term(), term(), String.t(), (String.t(), term() -> term())) ::
          {:ok, map()} | {:error, term()}
  def run(prefix, id, body, actor, fetch) do
    with {:ok, view} <- fetch.(prefix, id),
         {:ok, reason} <- reason(body),
         :ok <- withdrawable_state(view) do
      case once(prefix, view, reason, actor) do
        {:ok, :ok} -> fetch.(prefix, id)
        {:error, :moved} -> moved(prefix, id, fetch)
        {:error, other} -> {:error, other}
      end
    end
  end

  # A lock wait over the bound, or a deadlock this transaction loses, rolled everything back: busy.
  defp once(prefix, view, reason, actor) do
    Repo.transaction(fn -> locked(prefix, view, reason, actor) end)
  rescue
    error in Postgrex.Error ->
      case Contention.contention_code(error) do
        {:ok, _code} -> {:error, :busy}
        :error -> reraise error, __STACKTRACE__
      end
  end

  defp reason(%{"reason" => reason}) when is_binary(reason) do
    cond do
      byte_size(reason) > @reason_max_bytes -> {:error, {:unprocessable, :reason_too_long}}
      not String.valid?(reason) or String.contains?(reason, <<0>>) -> {:error, :reason_invalid}
      true -> Documents.validate_cancel_reason(reason)
    end
  end

  defp reason(%{} = body), do: Documents.validate_cancel_reason(Map.get(body, "reason"))
  defp reason(_body), do: {:error, :reason_invalid}

  defp withdrawable_state(%{state: "issued"}), do: :ok

  defp withdrawable_state(%{state: state}) when state in ["posted", "reversed"],
    do: {:error, :document_posted}

  defp withdrawable_state(%{state: state}) when state in ["draft", "cancelled"],
    do: {:error, :document_not_issued}

  defp withdrawable_state(_other), do: {:error, :request_not_pending}

  # One transaction: a refused step leaves the instance, its tasks and the document as they were.
  defp locked(prefix, view, reason, actor) do
    # the cancel below runs nested, so it does not bound its own lock waits: bound them here
    {:ok, _} = Contention.set_cancel_lock_timeout(Repo, false)

    with :ok <- not_acquisition(prefix, view.id),
         [_ | _] = requests <- pending_requests(prefix, view.id),
         :ok <- authored_by(requests, actor),
         :ok <- person(prefix, actor),
         %{} = issued <- Posting.issued(prefix, view.id) || {:error, :moved},
         :ok <- cancel_requests(prefix, requests, actor),
         {:ok, _version} <- cancel_document(prefix, view, issued, reason, actor),
         :ok <- audit(prefix, view, issued, requests, reason, actor) do
      :ok
    else
      [] -> Repo.rollback(:moved)
      {:error, error} -> Repo.rollback(error)
    end
  end

  # Another request got there first (an approval, a cancel): answer from the document as it is now.
  defp moved(prefix, id, fetch) do
    with {:ok, view} <- fetch.(prefix, id),
         :ok <- withdrawable_state(view) do
      {:error, :request_not_pending}
    end
  end

  defp not_acquisition(prefix, id) do
    ids = definition_ids(prefix, [@acquire_definition])

    active? =
      Repo.exists?(
        from(p in InstanceProjection,
          where:
            p.status == :active and p.definition_id in ^ids and
              fragment("?->>'document_id' = ?", p.variables, ^id)
        ),
        prefix: prefix
      )

    if active?, do: {:error, :request_not_pending}, else: :ok
  end

  # The pending posting tasks of the document with the person who started each instance.
  defp pending_requests(prefix, id) do
    ids = definition_ids(prefix, Kinds.definition_names())

    Repo.all(
      from(t in Task,
        join: p in InstanceProjection,
        on: p.instance_id == t.instance_id,
        where:
          t.status == :pending and t.node_id in ^@post_nodes and p.status == :active and
            p.definition_id in ^ids and fragment("?->>'document_id' = ?", p.variables, ^id),
        order_by: [asc: t.instance_id, asc: t.id],
        select: %{
          task_id: t.id,
          node_id: t.node_id,
          instance_id: t.instance_id,
          started_by: p.started_by
        }
      ),
      prefix: prefix
    )
  end

  defp definition_ids(prefix, names) do
    Repo.all(
      from(d in ProcessDefinition,
        where: d.name in ^names and d.owner_module == "assets",
        select: d.id
      ),
      prefix: prefix
    ) ++ Enum.flat_map(names, &Bindings.ids_for(prefix, &1))
  end

  # Stage 2 of D-224 (an administrator override) is not built: only the author passes.
  defp authored_by(requests, actor) do
    if Enum.all?(requests, &(&1.started_by == actor)),
      do: :ok,
      else: {:error, :not_request_author}
  end

  defp person(prefix, actor) do
    if ServicePrincipal.flagged?(Repo.get(User, actor, prefix: prefix)),
      do: {:error, :service_principal},
      else: :ok
  end

  defp cancel_requests(prefix, requests, actor) do
    requests
    |> Enum.map(& &1.instance_id)
    |> Enum.uniq()
    |> Enum.reduce_while(:ok, fn instance_id, :ok ->
      attrs = %{actor_id: actor, idempotency_key: "assets-author-withdraw:#{instance_id}"}

      case Engine.cancel_instance(instance_id, attrs, prefix: prefix) do
        {:ok, _} -> {:cont, :ok}
        {:error, {:instance_already_terminal, _}} -> {:halt, {:error, :moved}}
        {:error, busy} when busy in [:busy, :cancel_contention] -> {:halt, {:error, :busy}}
        {:error, other} -> {:halt, {:error, log_internal(other)}}
      end
    end)
  end

  defp cancel_document(prefix, view, issued, reason, actor) do
    args = %{document_id: view.id, version_no: issued.version_no, reason: reason}

    case Documents.cancel(prefix, args, actor) do
      {:ok, version} -> {:ok, version}
      {:error, :not_issued} -> {:error, :document_not_issued}
      {:error, :not_found} -> {:error, :not_found}
      {:error, {:unprocessable, reason}} -> {:error, {:unprocessable, reason}}
      {:error, :busy} -> {:error, :busy}
      {:error, other} -> {:error, log_internal(other)}
    end
  end

  defp audit(prefix, view, issued, requests, reason, actor) do
    Enum.reduce_while(requests, :ok, fn request, :ok ->
      attrs = %{
        actor_id: actor,
        action: "task.withdrawn",
        resource_type: "task",
        resource_id: request.task_id,
        before_state: %{"status" => "pending"},
        after_state: %{
          "status" => "cancelled",
          "instance_id" => request.instance_id,
          "node_id" => request.node_id,
          "document_id" => view.id,
          "version_no" => issued.version_no,
          "reason" => reason
        },
        trace_id: nil
      }

      case Audit.insert_entry(Repo, attrs, prefix) do
        {:ok, _entry} -> {:cont, :ok}
        {:error, other} -> {:halt, {:error, log_internal(other)}}
      end
    end)
  end

  defp log_internal(reason) do
    tag = if is_tuple(reason) and tuple_size(reason) > 0, do: elem(reason, 0), else: reason
    Logger.warning("assets withdraw refused: #{inspect(tag)}")
    :internal
  end
end

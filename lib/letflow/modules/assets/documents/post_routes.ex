defmodule Letflow.Modules.Assets.Documents.PostRoutes do
  @moduledoc """
  REQ-752 criterion 4 and the REQ-756 gap (BP-ASSETS-09): the work of `POST documents/:id/post` and
  `POST documents/:id/cancel`.

  `posting_missing/2` is the fact the read route carries for the screen: it tells the user that the
  posting of an issued document was never started, so the two actions above are worth offering.

  Neither route writes a ledger row. The entry is written only when the TENANT_ADMIN completes the
  commission task, and `Posting.reverse/6` stays the only core reversal.

  * `retry_post/4` (`AssetsPost`) starts the posting instance of an ISSUED document whose start was
    lost after the issue committed (`Documents.issue/4` logs that failure and answers 200). Refusals:
    `:posting_pending` (an instance or a pending task exists), `:document_posted` (posted or
    reversed), `:document_cancelled`, `:document_not_issued` (a draft), `:request_not_pending` (a
    kind that posts nothing, or a fixed-asset acquisition that runs its own composite).
  * `cancel/5` (`AssetsReverse`, never grantable) cancels the issued version of a REVERSED document or
    of an ISSUED one with no posting and no pending task (the document is then `cancelled`; an
    already cancelled one answers as it is). Refusals: `:document_posted` (posted, not reversed),
    `:posting_pending`, `:document_not_issued`, `:reason_invalid`, `{:unprocessable, atom}`.
  """

  import Ecto.Query, only: [from: 2]

  require Logger

  alias Letflow.Documents
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Modules.Assets.Documents.Kinds
  alias Letflow.Modules.Assets.Documents.Posting
  alias Letflow.Repo

  @default_reason "cancelled by the administrator"
  @reason_max_bytes 2_000

  @doc """
  Whether the retry route would accept the document: its posting start was lost.

  The checks are the ones of `retry_post/4` (`retryable_state/1`, `postable/2`, `nothing_started/2` and
  `not_acquisition/1`), so the field and the route cannot disagree. The definition of the kind is not
  read here: a tenant that switched its definition off is refused at the route with
  `definition_not_active`.
  """
  @spec posting_missing(String.t(), map()) :: boolean()
  def posting_missing(prefix, view) do
    match?(:ok, retryable_state(view)) and
      match?(:ok, postable(prefix, view)) and
      match?(:ok, nothing_started(prefix, view.id)) and
      issued_without_acquisition?(prefix, view)
  end

  defp issued_without_acquisition?(prefix, view) do
    case Posting.issued(prefix, view.id) do
      nil -> false
      issued -> match?(:ok, not_acquisition(issued))
    end
  end

  @doc "Retry route. `fetch` is `fn prefix, id -> {:ok, view} | {:error, term} end`."
  @spec retry_post(String.t(), term(), map(), (String.t(), term() -> term())) ::
          {:ok, map()} | {:error, term()}
  def retry_post(prefix, id, %{actor_id: actor, activator: activator}, fetch) do
    with {:ok, view} <- fetch.(prefix, id),
         :ok <- retryable_state(view),
         :ok <- postable(prefix, view),
         :ok <- nothing_started(prefix, view.id),
         %{} = issued <- Posting.issued(prefix, view.id) || {:error, :request_not_pending},
         :ok <- not_acquisition(issued),
         :ok <- active(prefix, view, activator),
         {:ok, _instance} <- start(prefix, view, issued, actor) do
      fetch.(prefix, id)
    end
  end

  @doc "Cancel route. `body` is the decoded JSON map (`reason` optional)."
  @spec cancel(String.t(), term(), term(), String.t(), (String.t(), term() -> term())) ::
          {:ok, map()} | {:error, term()}
  def cancel(prefix, id, body, actor, fetch) do
    with {:ok, view} <- fetch.(prefix, id),
         {:ok, reason} <- reason(body),
         :ok <- cancellable(prefix, view) do
      if view.state == "cancelled",
        do: {:ok, view},
        else: do_cancel(prefix, view, reason, actor, fetch)
    end
  end

  defp do_cancel(prefix, view, reason, actor, fetch) do
    case Posting.issued(prefix, view.id) do
      %{version_no: version_no} ->
        args = %{document_id: view.id, version_no: version_no, reason: reason}

        case Documents.cancel(prefix, args, actor) do
          {:ok, _version} -> fetch.(prefix, view.id)
          {:error, :not_issued} -> {:error, :document_not_issued}
          {:error, :not_found} -> {:error, :not_found}
          {:error, {:unprocessable, _} = refused} -> {:error, refused}
          {:error, :busy} -> {:error, :busy}
          {:error, other} -> {:error, log_internal(other)}
        end

      nil ->
        {:error, :document_not_issued}
    end
  end

  defp retryable_state(%{state: "issued"}), do: :ok

  defp retryable_state(%{state: state}) when state in ["posted", "reversed"],
    do: {:error, :document_posted}

  defp retryable_state(%{state: "cancelled"}), do: {:error, :document_cancelled}
  defp retryable_state(_view), do: {:error, :document_not_issued}

  defp postable(_prefix, %{kind: kind}) do
    if Kinds.get(kind).posts?, do: :ok, else: {:error, :request_not_pending}
  end

  # No pending task and no active instance of the document: the start really was lost.
  defp nothing_started(prefix, id) do
    %{post: post, reverse: reverse} = Posting.pending(prefix, id)
    if post or reverse or active_instance?(prefix, id), do: {:error, :posting_pending}, else: :ok
  end

  defp active_instance?(prefix, id) do
    Repo.exists?(
      from(p in InstanceProjection,
        where: p.status == :active and fragment("?->>'document_id' = ?", p.variables, ^id)
      ),
      prefix: prefix
    )
  end

  defp not_acquisition(%{content: %{"header" => %{"acquisition" => true}}}),
    do: {:error, :request_not_pending}

  defp not_acquisition(_issued), do: :ok

  defp active(prefix, view, activator) do
    case Posting.ensure_active(prefix, Kinds.get(view.kind).definition, activator) do
      :ok -> :ok
      :error -> {:error, :definition_not_active}
    end
  end

  defp start(prefix, view, issued, actor) do
    case Posting.start_post(prefix, view, issued, actor) do
      {:ok, instance} ->
        {:ok, instance}

      {:error, reason} ->
        {:error, log_internal(reason)}
    end
  end

  defp cancellable(_prefix, %{state: "reversed"}), do: :ok
  defp cancellable(_prefix, %{state: "cancelled"}), do: :ok
  defp cancellable(_prefix, %{state: "posted"}), do: {:error, :document_posted}

  defp cancellable(prefix, %{state: "issued"} = view) do
    nothing_started(prefix, view.id)
  end

  defp cancellable(_prefix, _view), do: {:error, :document_not_issued}

  defp reason(%{"reason" => reason}) when is_binary(reason) do
    cond do
      byte_size(reason) > @reason_max_bytes -> {:error, {:unprocessable, :reason_too_long}}
      not String.valid?(reason) or String.contains?(reason, <<0>>) -> {:error, :reason_invalid}
      true -> Documents.validate_cancel_reason(reason)
    end
  end

  defp reason(%{"reason" => _other}), do: {:error, :reason_invalid}
  defp reason(%{}), do: {:ok, @default_reason}
  defp reason(_not_an_object), do: {:error, :reason_invalid}

  defp log_internal(reason) do
    tag = if is_tuple(reason) and tuple_size(reason) > 0, do: elem(reason, 0), else: reason
    Logger.warning("assets post route refused: #{inspect(tag)}")
    :internal
  end
end

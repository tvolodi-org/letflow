defmodule Letflow.Modules.FixtureLedgerPost.Handlers do
  @moduledoc """
  Handler functions of `Letflow.Modules.FixtureLedgerPost` (REQ-684). `post_alpha` and `post_beta`
  are the handlers that register `posts_ledger`: they write their bookkeeping row through
  `Letflow.Entities.HandlerWrites.create/3` and, when the optional `"posting"` argument is given
  (a string-keyed map: `ledger_id`, `cause`, `document_type`, `document_id`, `client_op_id`,
  `legs` with `k`/`quantity`/`unit_ref`, plus test hooks), one `HandlerWrites.post/3` (REQ-685);
  `"twice"` posts the command a second time in the same call, `"before"` makes that many extra
  `create/3` calls first (write-slot budget tests). `plain` only writes the bookkeeping row.
  Contract: `(multi, ctx, args) :: {:ok, multi} | {:error, :invalid_arguments | :not_permitted}`;
  `plain` declares outputs and also returns them (T-3451); a note starting `emit:` makes it answer
  an output map a test needs refused or cut.
  The platform scans (`handler_writes_callers_test.exs`, H4) cover this file.
  """

  alias Letflow.Entities.HandlerWrites

  # REQ-901: the same return from a posting and a non-posting registration.
  def refuse(_multi, _ctx, %{"code" => "record_version_conflict"}),
    do: {:error, {:refused, :record_version_conflict}}

  def refuse(_multi, _ctx, %{"code" => "master_inactive"}),
    do: {:error, {:refused, :master_inactive}}

  def refuse(_multi, _ctx, %{"code" => "something_else"}),
    do: {:error, {:refused, :something_else}}

  def refuse(_multi, _ctx, %{"code" => "not_permitted"}), do: {:error, :not_permitted}
  def refuse(_multi, _ctx, %{"code" => "invalid_arguments"}), do: {:error, :invalid_arguments}

  @spec post_alpha(Ecto.Multi.t(), Letflow.Entities.HandlerContext.t(), map()) ::
          {:ok, Ecto.Multi.t()} | {:error, :invalid_arguments | :not_permitted}
  def post_alpha(multi, ctx, args), do: note_and_post(multi, ctx, args, "fixture_ledger_post")

  @spec post_beta(Ecto.Multi.t(), Letflow.Entities.HandlerContext.t(), map()) ::
          {:ok, Ecto.Multi.t()} | {:error, :invalid_arguments | :not_permitted}
  def post_beta(multi, ctx, args), do: note_and_post(multi, ctx, args, "fixture_ledger_post:beta")

  @spec post_gamma(Ecto.Multi.t(), Letflow.Entities.HandlerContext.t(), map()) ::
          {:ok, Ecto.Multi.t()} | {:error, :invalid_arguments | :not_permitted}
  def post_gamma(multi, ctx, args),
    do: note_and_post(multi, ctx, args, "fixture_ledger_post:gamma")

  @spec plain(Ecto.Multi.t(), Letflow.Entities.HandlerContext.t(), map()) ::
          {:ok, Ecto.Multi.t(), map()} | {:error, :invalid_arguments | :not_permitted}
  def plain(multi, ctx, %{"note" => "context:actor"} = args) do
    identities = %{
      "actor_id" => ctx.actor_id,
      "subject_id" => ctx.subject_id,
      "activator_id" => ctx.activator_id
    }

    plain(multi, ctx, Map.put(args, "note", Jason.encode!(identities)))
  end

  def plain(multi, ctx, %{"note" => text} = args) when is_binary(text) do
    with {:ok, record_id} <- next_id(ctx),
         {:ok, multi} <- note(multi, ctx, args) do
      {:ok, multi, plain_outputs(text, record_id)}
    end
  end

  def plain(_multi, _ctx, _args), do: {:error, :invalid_arguments}

  defp next_id(ctx) do
    case HandlerWrites.next_record_id(ctx) do
      {:ok, record_id} -> {:ok, record_id}
      {:error, _refused} -> {:error, :not_permitted}
    end
  end

  defp plain_outputs("emit:reserved", id), do: %{"note_id" => id, "_sys.forged" => "x"}
  defp plain_outputs("emit:undeclared", id), do: %{"note_id" => id, "other" => "x"}
  defp plain_outputs("emit:bad_type", _id), do: %{"note_id" => 7}

  defp plain_outputs("emit:too_big", id),
    do: %{"note_id" => id, "note_text" => String.duplicate("x", 70_000)}

  defp plain_outputs(text, id), do: %{"note_id" => id, "note_text" => "seen " <> text}

  @spec make_note(Ecto.Multi.t(), Letflow.Entities.HandlerContext.t(), map()) ::
          {:ok, Ecto.Multi.t()} | {:error, :invalid_arguments | :not_permitted}
  def make_note(multi, ctx, %{"note" => note, "active" => active})
      when is_binary(note) and is_boolean(active) do
    case HandlerWrites.create(multi, ctx, %{
           entity_type: "fxlp_note",
           field_values: %{"note" => note, "active" => active}
         }) do
      {:ok, multi} -> {:ok, multi}
      {:error, _contract_error} -> {:error, :not_permitted}
    end
  end

  def make_note(_multi, _ctx, _args), do: {:error, :invalid_arguments}

  # REQ-829: reads one record and writes the answers of read/3 and active?/3 into a note.
  @spec read_probe(Ecto.Multi.t(), Letflow.Entities.HandlerContext.t(), map()) ::
          {:ok, Ecto.Multi.t()} | {:error, :invalid_arguments | :not_permitted}
  def read_probe(multi, ctx, %{"type" => type, "id" => id}) when is_binary(type) do
    text =
      case HandlerWrites.read(ctx, type, id) do
        {:ok, map} ->
          Enum.join(
            [
              "ok",
              Map.get(map, "entity_type"),
              Map.get(map, "record_id"),
              Map.get(map, "note")
            ],
            " "
          )

        other ->
          inspect(other)
      end

    note(multi, ctx, %{
      "note" => text <> " active=" <> inspect(HandlerWrites.active?(ctx, type, id))
    })
  end

  def read_probe(_multi, _ctx, _args), do: {:error, :invalid_arguments}

  # REQ-829: reads once when `do_read` is true; writes nothing either way.
  @spec read_maybe(Ecto.Multi.t(), Letflow.Entities.HandlerContext.t(), map()) ::
          {:ok, Ecto.Multi.t()} | {:error, :invalid_arguments | :not_permitted}
  def read_maybe(multi, ctx, %{"id" => id, "do_read" => do_read}) when is_boolean(do_read) do
    if do_read, do: HandlerWrites.read(ctx, "fxlp_note", id)
    {:ok, multi}
  end

  def read_maybe(_multi, _ctx, _args), do: {:error, :invalid_arguments}

  # REQ-829: builds its posting only when the facade answers as it does in a dry build.
  @spec post_reading(Ecto.Multi.t(), Letflow.Entities.HandlerContext.t(), map()) ::
          {:ok, Ecto.Multi.t()} | {:error, :invalid_arguments | :not_permitted}
  def post_reading(multi, ctx, %{"posting" => posting} = args) do
    id = Ecto.UUID.generate()

    if HandlerWrites.read(ctx, "fxlp_note", id) == {:error, :dry_build} and
         HandlerWrites.active?(ctx, "fxlp_note", id) == false do
      post(multi, ctx, posting, "fixture_ledger_post", args)
    else
      {:ok, multi}
    end
  end

  def post_reading(_multi, _ctx, _args), do: {:error, :invalid_arguments}

  # REQ-902: reads one document version and writes the answer (JSON for `{:ok, map}`) into a note.
  @spec read_doc(Ecto.Multi.t(), Letflow.Entities.HandlerContext.t(), map()) ::
          {:ok, Ecto.Multi.t()} | {:error, :invalid_arguments | :not_permitted}
  def read_doc(multi, ctx, %{"document_id" => id, "version_no" => version_no}) do
    text =
      case HandlerWrites.read_document_version(ctx, id, version_no) do
        {:ok, map} -> "ok " <> Jason.encode!(map)
        other -> inspect(other)
      end

    note(multi, ctx, %{"note" => text})
  end

  def read_doc(_multi, _ctx, _args), do: {:error, :invalid_arguments}

  # REQ-902: reads once when `do_read` is true; writes nothing either way.
  @spec read_doc_maybe(Ecto.Multi.t(), Letflow.Entities.HandlerContext.t(), map()) ::
          {:ok, Ecto.Multi.t()} | {:error, :invalid_arguments | :not_permitted}
  def read_doc_maybe(multi, ctx, %{"document_id" => id, "version_no" => v, "do_read" => do_read})
      when is_boolean(do_read) do
    if do_read, do: HandlerWrites.read_document_version(ctx, id, v)
    {:ok, multi}
  end

  def read_doc_maybe(_multi, _ctx, _args), do: {:error, :invalid_arguments}

  # REQ-902: builds its posting only when the facade answers as it does in a dry build.
  @spec post_reading_doc(Ecto.Multi.t(), Letflow.Entities.HandlerContext.t(), map()) ::
          {:ok, Ecto.Multi.t()} | {:error, :invalid_arguments | :not_permitted}
  def post_reading_doc(multi, ctx, %{"posting" => posting} = args) do
    if HandlerWrites.read_document_version(ctx, Ecto.UUID.generate(), 1) == {:error, :dry_build} do
      post(multi, ctx, posting, "fixture_ledger_post", args)
    else
      {:ok, multi}
    end
  end

  def post_reading_doc(_multi, _ctx, _args), do: {:error, :invalid_arguments}

  # T-3095: creates and issues one document (`HandlerWrites.create_and_issue_document/3`) and
  # writes the ids it was told into a note.
  @spec issue_doc(Ecto.Multi.t(), Letflow.Entities.HandlerContext.t(), map()) ::
          {:ok, Ecto.Multi.t()} | {:error, :invalid_arguments | :not_permitted}
  def issue_doc(multi, ctx, %{"type" => type, "unit" => unit}) do
    command = %{type_key: type, issuing_org_unit_id: unit, content: %{"amount" => 1}}

    case HandlerWrites.create_and_issue_document(multi, ctx, command) do
      {:ok, multi, ids} -> note(multi, ctx, %{"note" => Jason.encode!(ids)})
      {:error, :document_type_not_registered} -> {:error, :invalid_arguments}
      {:error, _other} -> {:error, :not_permitted}
    end
  end

  def issue_doc(_multi, _ctx, _args), do: {:error, :invalid_arguments}

  # T-3455: reads the SAVED completion values of a named earlier HUMAN_TASK of this instance
  # (`HandlerWrites.completed_task_output/2`) and writes the answer into a note. The node id is an
  # argument, so the DEFINITION names the task it wants read; the platform cuts the answer to that
  # task's declared form keys and the handler bounds the values itself.
  @spec record_task_output(Ecto.Multi.t(), Letflow.Entities.HandlerContext.t(), map()) ::
          {:ok, Ecto.Multi.t()} | {:error, :invalid_arguments | :not_permitted}
  def record_task_output(multi, ctx, %{"task_node" => node_id}) when is_binary(node_id) do
    case HandlerWrites.completed_task_output(ctx, node_id) do
      {:ok, values} ->
        if bounded?(values) do
          note(multi, ctx, %{"note" => Jason.encode!(values)})
        else
          {:error, :invalid_arguments}
        end

      {:error, _reason} ->
        {:error, :invalid_arguments}
    end
  end

  def record_task_output(_multi, _ctx, _args), do: {:error, :invalid_arguments}

  # The handler's own bound (the platform cuts the map, the handler decides what a value may be).
  defp bounded?(values) do
    Enum.all?(values, fn {_key, value} ->
      is_binary(value) and byte_size(value) <= 4_000
    end)
  end

  defp note_and_post(multi, ctx, args, ledger_id) do
    with {:ok, multi} <- extra_notes(multi, ctx, Map.get(args, "before", 0)),
         {:ok, multi} <- note(multi, ctx, args, Map.get(args, "skip_note") == true) do
      case Map.get(args, "posting") do
        posting when is_map(posting) -> post(multi, ctx, posting, ledger_id, args)
        _none -> {:ok, multi}
      end
    end
  end

  defp extra_notes(multi, _ctx, 0), do: {:ok, multi}

  defp extra_notes(multi, ctx, n) when is_integer(n) and n > 0 do
    Enum.reduce_while(1..n, {:ok, multi}, fn _i, {:ok, acc} ->
      case HandlerWrites.create(acc, ctx, %{
             entity_type: "fxlp_note",
             field_values: %{"note" => "x"}
           }) do
        {:ok, next} -> {:cont, {:ok, next}}
        {:error, _} -> {:halt, {:error, :not_permitted}}
      end
    end)
  end

  defp post(multi, ctx, posting, ledger_id, args) do
    command = command(posting, {ledger_id, op_id(ctx, ledger_id)})

    with {:ok, multi} <- do_post(multi, ctx, command) do
      if Map.get(args, "twice") == true, do: do_post(multi, ctx, command), else: {:ok, multi}
    end
  end

  defp do_post(multi, ctx, command) do
    case HandlerWrites.post(multi, ctx, command) do
      {:ok, multi} -> {:ok, multi}
      {:error, _contract_error} -> {:error, :not_permitted}
    end
  end

  # The command the policy sees: atom keys from the whitelist only, legs rebuilt.
  @keys ~w(ledger_id cause document_type document_id related_document_id client_op_id reason_code
           reverses_entry_id scope_ref client_event_time device_id client_seq prefix subject_id
           credential)a

  @explosions %{
    "raise" => :raise,
    "exit" => :exit,
    "throw" => :throw,
    "other_code" => :other_code,
    "not_a_tuple" => :not_a_tuple,
    "bad_reason" => :bad_reason
  }

  defp command(posting, {ledger_id, op_id}) do
    base =
      for key <- @keys, Map.has_key?(posting, Atom.to_string(key)), into: %{} do
        {key, Map.fetch!(posting, Atom.to_string(key))}
      end

    base = Map.put_new(base, :ledger_id, ledger_id)

    base =
      Map.put_new(
        base,
        :client_op_id,
        op_id
      )

    base =
      case Map.get(posting, "legs") do
        legs when is_list(legs) -> Map.put(base, :legs, Enum.map(legs, &leg/1))
        _ -> Map.put_new(base, :legs, [])
      end

    case Map.get(posting, "explode") do
      nil -> base
      kind -> Map.put(base, :explode, Map.fetch!(@explosions, kind))
    end
  end

  defp op_id(%{origin: {_tag, id}}, ledger_id), do: "op-" <> id <> "-" <> ledger_id

  defp leg(leg) when is_map(leg) do
    %{
      k: Map.get(leg, "k"),
      quantity: Map.get(leg, "quantity"),
      unit_ref: Map.get(leg, "unit_ref")
    }
  end

  defp leg(other), do: other

  defp note(multi, _ctx, args, true) when is_map(args), do: {:ok, multi}
  defp note(multi, ctx, args, false), do: note(multi, ctx, args)

  defp note(multi, ctx, %{"note" => note}) when is_binary(note) do
    case HandlerWrites.create(multi, ctx, %{
           entity_type: "fxlp_note",
           field_values: %{"note" => note}
         }) do
      {:ok, multi} -> {:ok, multi}
      {:error, _contract_error} -> {:error, :not_permitted}
    end
  end

  defp note(_multi, _ctx, _args), do: {:error, :invalid_arguments}
end

defmodule Letflow.Modules.Stock.ConclusionAttachments do
  @moduledoc """
  X4 slice X1 / BP-STOCK-59 (`docs/bp/stock/conclusions-x4-attachment.md` section 5): the files kept
  with a conclusion -- the scan of the paper the authority gave, and its annexes.

  The bytes live in the core attachment service (`Letflow.Attachments`) under the owner
  `stock_conclusion` and the purpose `scan`. That purpose is a `:document` purpose in the owner
  registry (`Letflow.Attachments.Owners`): a PDF by its first bytes, at most ten MiB, no thumbnail
  (design A-2), at most five files per conclusion (design A-1). The service owns the storage, the
  caps, the rate limit, the replay, the virus scan and the audit lines; this module owns the rules
  the service does not know: the conclusion must exist, its state decides the write, and a file is
  reachable only through its own conclusion.

  | Method and path below `/conclusions/:id/attachments` | What | Permission |
  |---|---|---|
  | `GET` | the list of the files | `StockRead` |
  | `POST` (multipart, the part is named `file`) | add a file | `StockPost` |
  | `PUT /:attachment_id` | replace the file | `StockPost` |
  | `DELETE /:attachment_id` | delete the file | `StockPost` |
  | `GET /:attachment_id/content` | the bytes | `StockRead` |

  The state of the conclusion decides the write (design section 1.2): a draft takes every write, a
  registered conclusion takes a new file (the paper may arrive after the registration) but never a
  replaced or a deleted one -- 409 `conclusion_registered` (EEC Collegium Decision No. 45, item 3:
  an issued conclusion is not changed) -- and a cancelled conclusion takes nothing, 409
  `conclusion_cancelled`.

  **Replace** is one action for the user: the new file is added and the old one is removed, so two
  audit lines are written (`attachment.added` and `attachment.removed`). The same bytes twice are
  not an error: the file that is already there is kept and nothing is written. When the conclusion
  already holds the maximum number of files, the old file goes first and the new one goes in its
  place.

  A conclusion of another company is the same 404 as an unknown one (INV-5), and a file id of
  another conclusion is the same 404, because the service reads a link under the owner of the
  conclusion alone. The bytes are served with their own type, `nosniff`, `inline` with the file
  name in it and `cache-control: private, max-age=86400`.

  Refusals are problem bodies with a fixed `reason`: 422 for a malformed upload
  (`file_required`, `document_too_large`, `document_type_not_allowed`, `document_malformed`,
  `file_name_invalid`, `owner_cap_reached`), 409 for the state of the conclusion and for a locked
  file, 404 for an unknown conclusion or file, 429 for the upload rate and 503 for an unavailable
  scanner.
  """

  import Plug.Conn

  alias Letflow.Api.{Error, ModuleGuard, Response}
  alias Letflow.Attachments
  alias Letflow.Attachments.Document
  alias Letflow.Modules.ReadApi
  alias Letflow.Modules.Stock.ActorLabel
  alias Letflow.Modules.Stock.Conclusions

  @owner_kind "stock_conclusion"
  @purpose "scan"
  @type_name "stock_conclusion"
  # The cap of a document lives in the checker of the service; the module reads it from there.
  @max_bytes Document.max_bytes()

  @doc "The list of the files of one conclusion."
  @spec list(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def list(conn, access) do
    case conclusion(access, conn) do
      {:ok, conclusion} ->
        Response.ok(conn, view(conn, access, conclusion))

      {:error, :not_found} ->
        Response.not_found(conn)
    end
  end

  @doc "Adds one file to a conclusion (multipart, the part is named `file`)."
  @spec upload(Plug.Conn.t(), map()) :: Plug.Conn.t()
  def upload(conn, access) do
    with {:ok, conclusion} <- conclusion(access, conn),
         :ok <- addable(conclusion),
         {:ok, upload} <- file_part(conn),
         {:ok, bytes} <- read_upload(upload) do
      attrs = %{purpose: @purpose, original: bytes, file_name: upload.filename}

      case Attachments.add(
             access.prefix,
             owner(conclusion),
             attrs,
             ctx(conn, access, &addable/1)
           ) do
        {:ok, link, :created} ->
          Response.created(conn, file_view(link, access.prefix, summaries(access, conclusion)))

        {:ok, link, :replayed} ->
          Response.ok(conn, file_view(link, access.prefix, summaries(access, conclusion)))

        {:error, reason} ->
          refuse(conn, reason)
      end
    else
      {:error, :not_found} -> Response.not_found(conn)
      {:error, {:conflict, reason}} -> problem(conn, 409, reason)
      {:error, reason} -> refuse(conn, reason)
    end
  end

  @doc "Replaces the file of one row with a new one (multipart, the part is named `file`)."
  @spec replace(Plug.Conn.t(), map(), term()) :: Plug.Conn.t()
  def replace(conn, access, attachment_id) do
    with {:ok, conclusion} <- conclusion(access, conn),
         :ok <- mutable(conclusion),
         {:ok, old} <- link(access, conclusion, attachment_id),
         {:ok, upload} <- file_part(conn),
         {:ok, bytes} <- read_upload(upload) do
      attrs = %{purpose: @purpose, original: bytes, file_name: upload.filename}
      owner = owner(conclusion)

      case Attachments.add(access.prefix, owner, attrs, ctx(conn, access, &mutable/1)) do
        # The same bytes: the file that is already there is kept and nothing is written.
        {:ok, new, :replayed} when new.id == old.id ->
          Response.ok(conn, file_view(old, access.prefix, summaries(access, conclusion)))

        {:ok, new, :replayed} ->
          case remove(conn, access, conclusion, old) do
            {:ok, _link} ->
              Response.ok(conn, file_view(new, access.prefix, summaries(access, conclusion)))

            {:error, reason} ->
              refuse(conn, reason)
          end

        {:ok, new, :created} ->
          case remove(conn, access, conclusion, old) do
            {:ok, _link} ->
              Response.ok(conn, file_view(new, access.prefix, summaries(access, conclusion)))

            {:error, reason} ->
              refuse(conn, reason)
          end

        # The conclusion already holds the maximum number of files: the old file goes first, so
        # the new one takes its place.
        {:error, :owner_cap_reached} ->
          case remove(conn, access, conclusion, old) do
            {:ok, _link} ->
              case Attachments.add(access.prefix, owner, attrs, ctx(conn, access, &addable/1)) do
                {:ok, new, _tag} ->
                  Response.ok(conn, file_view(new, access.prefix, summaries(access, conclusion)))

                {:error, reason} ->
                  refuse(conn, reason)
              end

            {:error, reason} ->
              refuse(conn, reason)
          end

        {:error, reason} ->
          refuse(conn, reason)
      end
    else
      {:error, :not_found} -> Response.not_found(conn)
      {:error, {:conflict, reason}} -> problem(conn, 409, reason)
      {:error, reason} -> refuse(conn, reason)
    end
  end

  @doc "Deletes one file of a conclusion."
  @spec delete(Plug.Conn.t(), map(), term()) :: Plug.Conn.t()
  def delete(conn, access, attachment_id) do
    with {:ok, conclusion} <- conclusion(access, conn),
         :ok <- mutable(conclusion),
         {:ok, old} <- link(access, conclusion, attachment_id) do
      case Attachments.delete(
             access.prefix,
             owner(conclusion),
             old.id,
             ctx(conn, access, &mutable/1),
             true
           ) do
        {:ok, _link} -> Response.no_content(conn)
        {:error, reason} -> refuse(conn, reason)
      end
    else
      {:error, :not_found} -> Response.not_found(conn)
      {:error, {:conflict, reason}} -> problem(conn, 409, reason)
    end
  end

  @doc "The bytes of one file of a conclusion."
  @spec content(Plug.Conn.t(), map(), term()) :: Plug.Conn.t()
  def content(conn, access, attachment_id) do
    with {:ok, conclusion} <- conclusion(access, conn),
         {:ok, blob} <-
           Attachments.content(access.prefix, owner(conclusion), attachment_id, :original) do
      conn
      |> put_resp_content_type(Map.fetch!(blob, :content_type), nil)
      |> put_resp_header("x-content-type-options", "nosniff")
      |> put_resp_header("content-disposition", Document.content_disposition(blob[:file_name]))
      |> put_resp_header("cache-control", "private, max-age=86400")
      |> send_resp(200, Map.fetch!(blob, :bytes))
    else
      {:error, :not_found} -> Response.not_found(conn)
    end
  end

  # --- the conclusion and its state ---------------------------------------------------------------

  defp conclusion(access, conn) do
    ReadApi.lookup(access.prefix, conn.params["id"], [@type_name])
  end

  defp owner(conclusion), do: %{kind: @owner_kind, id: conclusion["record_id"]}

  # A registered conclusion takes a new file (the paper may arrive after the registration).
  defp addable(%{"state" => state}) when state in ["draft", "registered"], do: :ok
  defp addable(_conclusion), do: {:error, {:conflict, "conclusion_cancelled"}}

  # A registered conclusion is never changed (EEC Decision 45, item 3): its files stay as they are.
  defp mutable(%{"state" => "draft"}), do: :ok
  defp mutable(%{"state" => "registered"}), do: {:error, {:conflict, "conclusion_registered"}}
  defp mutable(_conclusion), do: {:error, {:conflict, "conclusion_cancelled"}}

  defp link(access, conclusion, attachment_id) do
    case Attachments.get(access.prefix, owner(conclusion), attachment_id) do
      {:ok, link} -> {:ok, link}
      {:error, :not_found} -> {:error, :not_found}
    end
  end

  # Removes the old file of a replace.
  defp remove(conn, access, conclusion, old) do
    Attachments.delete(
      access.prefix,
      owner(conclusion),
      old.id,
      ctx(conn, access, &mutable/1),
      true
    )
  end

  # --- the upload --------------------------------------------------------------------------------

  defp file_part(conn) do
    case Map.keys(conn.body_params) -- ["file"] do
      [] ->
        case Map.get(conn.body_params, "file") do
          %Plug.Upload{} = upload -> {:ok, upload}
          _other -> {:error, :file_required}
        end

      [field | _rest] ->
        {:error, {:field_not_allowed, field}}
    end
  end

  # The byte bound runs before the file is read (INV-8, SF-01): the size on disk is checked
  # against the cap of a document, and only then are the bytes read.
  defp read_upload(%Plug.Upload{path: path}) do
    with {:ok, %{size: size}} <- File.stat(path),
         :ok <- within_cap(size),
         {:ok, bytes} <- File.read(path) do
      {:ok, bytes}
    else
      {:error, :document_too_large} = error -> error
      {:error, _reason} -> {:error, :io_error}
    end
  end

  defp within_cap(size) when size <= @max_bytes, do: :ok
  defp within_cap(_size), do: {:error, :document_too_large}

  # T-5451: the state of the conclusion was first read without a lock. The guard takes the lock of
  # the conclusions inside the file's own transaction and reads the state again, so a registration
  # or a cancellation cannot land between the check and the write.
  defp ctx(conn, access, rule) do
    guard = fn ->
      :ok = Conclusions.lock!(access.prefix)

      with {:ok, current} <- conclusion(access, conn), do: rule.(current)
    end

    %{actor_id: access.actor_id, trace_id: conn.assigns[:trace_id], guard: guard}
  end

  # --- the views ---------------------------------------------------------------------------------

  defp view(conn, access, conclusion) do
    owner = owner(conclusion)
    links = Attachments.list(access.prefix, owner, @purpose)
    summaries = summaries(access, conclusion)

    %{
      "conclusion_id" => conclusion["record_id"],
      "state" => conclusion["state"],
      "attachments" => Enum.map(links, &file_view(&1, access.prefix, summaries)),
      "can_write" => can_write?(conn),
      "limits" => limits()
    }
  end

  # The type and the size of the bytes live on the blob, so the summary of the link carries them.
  defp file_view(link, prefix, summaries) do
    summary = Map.get(summaries, link.id, %{})

    %{
      "id" => link.id,
      "position" => link.position,
      "is_main" => link.is_main,
      "file_name" => link.file_name,
      "content_type" => Map.get(summary, :content_type),
      "byte_size" => Map.get(summary, :byte_size),
      "inserted_at" => DateTime.to_iso8601(link.inserted_at),
      "uploaded_by" => uploaded_by(link),
      "uploaded_by_label" => uploaded_by_label(link, prefix)
    }
  end

  # The user who added the file, as a uuid string. The link carries the id as a binary id, which
  # Ecto holds as a uuid string; the raw bytes are read back as one.
  defp uploaded_by(link) do
    case link.uploaded_by do
      binary when is_binary(binary) and byte_size(binary) == 36 -> binary
      raw when is_binary(raw) and byte_size(raw) == 16 -> uuid_string(raw)
      _other -> nil
    end
  end

  defp uuid_string(raw) do
    case Ecto.UUID.load(raw) do
      {:ok, uuid} -> uuid
      _other -> nil
    end
  end

  defp uploaded_by_label(link, prefix) do
    case uploaded_by(link) do
      nil -> nil
      uuid -> ActorLabel.label(prefix, uuid)
    end
  end

  defp summaries(access, conclusion) do
    access.prefix
    |> Attachments.list_summaries(owner(conclusion), @purpose)
    |> Map.new(&{&1.id, &1})
  end

  defp can_write?(conn), do: match?({:ok, _}, ModuleGuard.check(conn, :StockPost))

  defp limits do
    {:ok, entry} = Letflow.Attachments.Owners.fetch(@owner_kind)
    rules = Map.fetch!(Map.fetch!(entry, :purposes), @purpose)

    %{
      "max_files" => Map.fetch!(rules, :max),
      "max_bytes" => Document.max_bytes()
    }
  end

  # --- refusals ----------------------------------------------------------------------------------

  defp refuse(conn, :not_found), do: Response.not_found(conn)
  defp refuse(conn, {:conflict, reason}), do: problem(conn, 409, reason)
  defp refuse(conn, :photo_locked), do: problem(conn, 409, "photo_locked")
  defp refuse(conn, :storage_quota_exceeded), do: problem(conn, 409, "storage_quota_exceeded")
  defp refuse(conn, :upload_rate_exceeded), do: problem(conn, 429, "upload_rate_exceeded")
  defp refuse(conn, :scan_unavailable), do: problem(conn, 503, "scan_unavailable")

  defp refuse(conn, {:field_not_allowed, field}),
    do: problem(conn, 422, "field_not_allowed", %{"field" => field})

  defp refuse(conn, reason)
       when reason in [
              :file_required,
              :document_too_large,
              :document_type_not_allowed,
              :document_malformed,
              :file_name_invalid,
              :owner_cap_reached,
              :io_error
            ],
       do: problem(conn, 422, Atom.to_string(reason))

  defp refuse(conn, _reason), do: Response.internal_error(conn)

  defp problem(conn, status, reason, extra \\ %{}) do
    base =
      case status do
        409 -> Error.conflict("request refused")
        429 -> Error.rate_limited("request refused")
        503 -> Error.service_unavailable("request refused")
        _ -> Error.unprocessable("request refused")
      end

    Response.send_problem(conn, %{
      base
      | extensions: Map.merge(extra, %{"reason" => reason})
    })
  end
end

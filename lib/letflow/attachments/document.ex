defmodule Letflow.Attachments.Document do
  @moduledoc """
  Byte-level check of a document for the attachment service (X4 slice P1, `docs/bp/stock/conclusions-x4-attachment.md`
  section 2.2). Pure.

  The kind of a purpose is `:document` in the owner registry (`Letflow.Attachments.Owners`). A document is a
  PDF when its first bytes are `%PDF-` (ISO 32000-1 file header); the content type the caller declares is
  never an input, exactly as for a picture. A document has no pixels, no width, no height and no thumbnail.
  The bytes are stored as they came: the virus and content scan of the service runs on them before they
  are written.

  The file name of an upload is a label only (`clean_name/1`): the path part is dropped, control
  characters are removed, at most 255 code points are kept, and it is never a path and never the name of
  a file on disk. `content_disposition/1` builds the inline header of a download from it without letting a
  quote, a line break or a non-ASCII byte into the header.
  """

  @max_bytes 10 * 1_048_576
  @name_max 255
  # A code point is at most 4 bytes; a longer name is refused before any per-character work (INV-8).
  @name_max_bytes 4 * 1024

  @type ok :: %{content_type: String.t(), width: nil, height: nil, bytes: binary()}

  @doc "The size cap of one document in bytes (10 MiB, design A-2)."
  @spec max_bytes() :: pos_integer()
  def max_bytes, do: @max_bytes

  @spec check(term()) ::
          {:ok, ok()}
          | {:error, :document_malformed | :document_too_large | :document_type_not_allowed}
  def check(bytes) when not is_binary(bytes) or bytes == <<>>, do: {:error, :document_malformed}
  def check(bytes) when byte_size(bytes) > @max_bytes, do: {:error, :document_too_large}

  def check(<<"%PDF-", _::binary>> = bytes),
    do: {:ok, %{content_type: "application/pdf", width: nil, height: nil, bytes: bytes}}

  def check(_), do: {:error, :document_type_not_allowed}

  @doc """
  The label of an uploaded file: `{:ok, nil | name}` or `{:error, :file_name_invalid}`. `nil` and an empty
  result give `nil`.
  """
  @spec clean_name(term()) :: {:ok, String.t() | nil} | {:error, :file_name_invalid}
  def clean_name(nil), do: {:ok, nil}

  def clean_name(name) when is_binary(name) and byte_size(name) > @name_max_bytes,
    do: {:error, :file_name_invalid}

  def clean_name(name) when is_binary(name) do
    if String.valid?(name) do
      cleaned =
        name
        |> String.split(["/", "\\"])
        |> List.last()
        |> String.replace(~r/[\x{0}-\x{1F}\x{7F}-\x{9F}\x{2028}\x{2029}]/u, "")
        |> String.trim()
        |> String.to_charlist()
        |> Enum.take(@name_max)
        |> List.to_string()
        |> String.trim()

      if cleaned in ["", ".", ".."], do: {:ok, nil}, else: {:ok, cleaned}
    else
      {:error, :file_name_invalid}
    end
  end

  def clean_name(_), do: {:error, :file_name_invalid}

  @doc """
  The `content-disposition` value of an inline download. The plain `filename` keeps ASCII letters, digits
  and `. - _ space` only; `filename*` carries the real name percent-encoded (RFC 6266).
  """
  @spec content_disposition(String.t() | nil) :: String.t()
  def content_disposition(nil), do: "inline"

  def content_disposition(name) when is_binary(name) do
    ascii = String.replace(name, ~r/[^A-Za-z0-9._\- ]/u, "_")
    "inline; filename=\"#{ascii}\"; filename*=UTF-8''#{URI.encode(name, &unreserved?/1)}"
  end

  defp unreserved?(c), do: c in ?a..?z or c in ?A..?Z or c in ?0..?9 or c in [?., ?-, ?_]
end

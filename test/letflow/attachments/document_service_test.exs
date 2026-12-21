defmodule Letflow.Attachments.DocumentServiceTest do
  @moduledoc """
  X4 slice P1 (T-4907): `Letflow.Attachments` with a document purpose (owner kind of
  `config/test.exs`, purpose `scan`, kind `:document`). The picture behaviour is pinned by
  `attachments_test.exs`, which passes unchanged.
  """
  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Attachments
  alias Letflow.Attachments.{Blob, Link}
  alias Letflow.Audit.Entry
  alias Letflow.AttachmentsImageFixture, as: Fx
  alias Letflow.{Repo, TenantFixture}

  @pdf "%PDF-1.4\n1 0 obj\n<<>>\nendobj\n%%EOF\n"
  @eicar "X5O!P%@AP[4\\PZX54(P^)7CC)7}$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*"

  setup do
    fx = TenantFixture.provisioned_tenant!(slug_prefix: "x4p1")
    actor = Ecto.UUID.generate()

    %{
      fx: fx,
      prefix: fx.schema_name,
      owner: %{kind: "attachments_document_test", id: Ecto.UUID.generate()},
      ctx: %{actor_id: actor, trace_id: "trace-x4p1"}
    }
  end

  defp add(c, bytes, extra \\ %{}) do
    Attachments.add(
      c.prefix,
      c.owner,
      Map.merge(%{purpose: "scan", original: bytes}, extra),
      c.ctx
    )
  end

  defp counts(c),
    do:
      {Repo.aggregate(Link, :count, prefix: c.prefix),
       Repo.aggregate(Blob, :count, prefix: c.prefix)}

  test "S-1 a PDF is added, listed with type, size and name, read back and deleted", c do
    pdf = @pdf <> "one"
    assert {:ok, link, :created} = add(c, pdf, %{file_name: "/tmp/../Conclusion 1.pdf"})
    assert link.file_name == "Conclusion 1.pdf"
    assert link.thumb_blob_id == nil

    assert [%{content_type: "application/pdf", byte_size: n, file_name: "Conclusion 1.pdf"}] =
             Attachments.list_summaries(c.prefix, c.owner, "scan")

    assert n == byte_size(pdf)

    assert {:ok, %{content_type: "application/pdf", bytes: ^pdf, file_name: "Conclusion 1.pdf"}} =
             Attachments.content(c.prefix, c.owner, link.id, :original)

    blob = Repo.one(from(b in Blob, select: {b.width, b.height}), prefix: c.prefix)
    assert blob == {nil, nil}

    assert {:ok, _} = Attachments.delete(c.prefix, c.owner, link.id, c.ctx, true)
    assert counts(c) == {0, 0}
  end

  test "S-2 a text file renamed .pdf is refused and nothing is written; the declared type is no input",
       c do
    assert {:error, :document_type_not_allowed} =
             add(c, "plain text", %{file_name: "x.pdf", content_type: "application/pdf"})

    assert counts(c) == {0, 0}
  end

  test "S-3 a document over the cap is refused with the size reason of a document", c do
    big = "%PDF-" <> :binary.copy("a", 10 * 1_048_576)
    assert {:error, :document_too_large} = add(c, big)
    assert counts(c) == {0, 0}
  end

  test "S-4 an EICAR file in a PDF is refused and nothing is written", c do
    assert {:error, :photo_infected} = add(c, "%PDF-1.4\n" <> @eicar)
    assert counts(c) == {0, 0}
  end

  test "S-5 a thumbnail is refused for a document; a picture is refused on a document purpose",
       c do
    assert {:error, :thumbnail_not_allowed} =
             add(c, @pdf, %{thumbnail: Fx.png(width: 4, height: 4)})

    assert {:error, :document_type_not_allowed} = add(c, Fx.jpeg(pad: 1))
    assert counts(c) == {0, 0}
  end

  test "S-6 the cap per owner, the replay and the audit line without bytes or name", c do
    assert {:ok, a, :created} = add(c, @pdf <> "a", %{file_name: "secret-name.pdf"})
    assert {:ok, ^a, :replayed} = add(c, @pdf <> "a", %{file_name: "other.pdf"})
    assert {:ok, _, :created} = add(c, @pdf <> "b")
    assert {:error, :owner_cap_reached} = add(c, @pdf <> "c")

    entries = Repo.all(from(e in Entry, where: e.action == "attachment.added"), prefix: c.prefix)
    assert length(entries) == 2
    refute inspect(entries) =~ "secret-name"
    refute inspect(entries) =~ "%PDF"
  end

  test "S-7 a picture purpose keeps no file name and works as before", c do
    owner = %{kind: "assets_card", id: Ecto.UUID.generate()}
    attrs = %{purpose: "photo", original: Fx.jpeg(pad: 7), file_name: "cat.jpg"}
    assert {:ok, link, :created} = Attachments.add(c.prefix, owner, attrs, c.ctx)
    assert link.file_name == nil

    assert {:ok, %{content_type: "image/jpeg", file_name: nil}} =
             Attachments.content(c.prefix, owner, link.id, :original)
  end

  test "S-8 the file of another owner is the same not_found (owner filter)", c do
    {:ok, link, :created} = add(c, @pdf)
    other = %{kind: "attachments_document_test", id: Ecto.UUID.generate()}
    assert {:error, :not_found} = Attachments.content(c.prefix, other, link.id, :original)
  end

  test "S-9 a file name that is not text is refused before anything is written", c do
    assert {:error, :file_name_invalid} = add(c, @pdf, %{file_name: <<0xFF, 0xFE>>})
    assert counts(c) == {0, 0}
  end
end

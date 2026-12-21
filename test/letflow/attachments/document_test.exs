defmodule Letflow.Attachments.DocumentTest do
  @moduledoc "X4 slice P1 (T-4907): the checker of a document and the label of its file name. Pure."
  use ExUnit.Case, async: true

  alias Letflow.Attachments.Document

  @pdf "%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF\n"

  describe "check/1" do
    test "D-1 a PDF passes with no width and no height" do
      assert {:ok, %{content_type: "application/pdf", width: nil, height: nil, bytes: @pdf}} =
               Document.check(@pdf)
    end

    test "D-2 a text file renamed .pdf is refused; the bytes decide" do
      assert {:error, :document_type_not_allowed} = Document.check("hello, I am a text file")
      assert {:error, :document_type_not_allowed} = Document.check(" %PDF-1.4")
      assert {:error, :document_type_not_allowed} = Document.check(<<0xFF, 0xD8, 0xFF, 0xE0>>)
    end

    test "D-3 empty and non-binary input is malformed" do
      assert {:error, :document_malformed} = Document.check(<<>>)
      assert {:error, :document_malformed} = Document.check(nil)
      assert {:error, :document_malformed} = Document.check(%{bytes: @pdf})
    end

    test "D-4 the cap is 10 MiB: at the cap passes, one byte over is refused" do
      cap = Document.max_bytes()
      assert cap == 10 * 1_048_576
      at = "%PDF-" <> :binary.copy("a", cap - 5)
      assert {:ok, _} = Document.check(at)
      assert {:error, :document_too_large} = Document.check(at <> "a")
    end
  end

  describe "clean_name/1" do
    test "N-1 the path part is dropped, both separators" do
      assert {:ok, "scan.pdf"} = Document.clean_name("/etc/passwd/../scan.pdf")
      assert {:ok, "scan.pdf"} = Document.clean_name("C:\\Users\\x\\scan.pdf")
      assert {:ok, nil} = Document.clean_name("dir/")
      assert {:ok, nil} = Document.clean_name("..")
    end

    test "N-2 control characters go, at most 255 code points stay" do
      assert {:ok, "ab.pdf"} = Document.clean_name("a\r\nb\x00.pdf")
      {:ok, long} = Document.clean_name(String.duplicate("я", 400))
      assert String.length(long) == 255
    end

    test "N-3 nil, empty and a name that is not text" do
      assert {:ok, nil} = Document.clean_name(nil)
      assert {:ok, nil} = Document.clean_name("   ")
      assert {:error, :file_name_invalid} = Document.clean_name(<<0xFF, 0xFE>>)
      assert {:error, :file_name_invalid} = Document.clean_name(123)
      assert {:error, :file_name_invalid} = Document.clean_name(String.duplicate("a", 5000))
    end
  end

  describe "content_disposition/1" do
    test "H-1 inline; a quote, a line break and a non-ASCII name stay out of the header" do
      assert Document.content_disposition(nil) == "inline"

      header = Document.content_disposition("a\"b; x.pdf")
      assert header =~ ~s|inline; filename="a_b_ x.pdf"|
      refute header =~ "\"" <> "b;"

      ru = Document.content_disposition("заключение.pdf")
      assert ru =~ "filename*=UTF-8''%D0%B7"
      assert ru =~ ~s|filename="__________.pdf"|
      refute ru =~ "\n"
    end
  end
end

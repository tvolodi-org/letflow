defmodule Letflow.Documents.PdfConverter.ConfigTest do
  @moduledoc "T-5384 (decision 0096): the environment variables of the converter client. No database."
  use ExUnit.Case, async: true

  alias Letflow.Documents.PdfConverter.Config

  test "nothing set writes nothing, so the converter stays off" do
    assert {:ok, []} = Config.parse(%{"LETFLOW_PDF_CONVERTER_ENABLED" => nil})
    assert {:ok, []} = Config.parse(%{"LETFLOW_PDF_CONVERTER_ENABLED" => "  "})
  end

  test "set values are parsed" do
    assert {:ok, parsed} =
             Config.parse(%{
               "LETFLOW_PDF_CONVERTER_ENABLED" => "true",
               "LETFLOW_PDF_CONVERTER_URL" => "http://converter:3000",
               "LETFLOW_PDF_CONVERTER_TIMEOUT_MS" => "1000",
               "LETFLOW_PDF_CONVERTER_MAX_INPUT_BYTES" => "10",
               "LETFLOW_PDF_CONVERTER_MAX_OUTPUT_BYTES" => "20"
             })

    assert Enum.sort(parsed) == [
             enabled: true,
             max_input_bytes: 10,
             max_output_bytes: 20,
             timeout_ms: 1000,
             url: "http://converter:3000"
           ]
  end

  test "an invalid value names the variable and only the variable" do
    for {name, value} <- [
          {"LETFLOW_PDF_CONVERTER_ENABLED", "yes"},
          {"LETFLOW_PDF_CONVERTER_URL", "http://user:secret@converter"},
          {"LETFLOW_PDF_CONVERTER_TIMEOUT_MS", "0"},
          {"LETFLOW_PDF_CONVERTER_MAX_INPUT_BYTES", "5MB"}
        ] do
      assert {:error, ^name} = Config.parse(%{name => value})
    end
  end
end

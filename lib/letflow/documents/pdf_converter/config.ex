defmodule Letflow.Documents.PdfConverter.Config do
  @moduledoc """
  Parses the OPTIONAL environment variables of the Word-to-PDF converter client (decision 0096)
  into the keys of `Letflow.Documents.PdfConverter`. Unset or blank writes nothing, so the
  defaults stand and the converter is off. An invalid value names the variable and never echoes
  the value (INV-4). `config/runtime.exs` reads the variables and passes them here.
  """

  @doc "`{:ok, keyword}` of the set values only, or `{:error, variable_name}`."
  @spec parse(%{optional(String.t()) => String.t() | nil}) ::
          {:ok, keyword()} | {:error, String.t()}
  def parse(env) do
    Enum.reduce_while(env, {:ok, []}, fn {name, raw}, {:ok, acc} ->
      case value(name, String.trim(raw || "")) do
        :unset -> {:cont, {:ok, acc}}
        {:ok, pair} -> {:cont, {:ok, [pair | acc]}}
        :error -> {:halt, {:error, name}}
      end
    end)
  end

  defp value(_name, ""), do: :unset

  defp value("LETFLOW_PDF_CONVERTER_ENABLED", v) when v in ["true", "false"],
    do: {:ok, {:enabled, v == "true"}}

  defp value("LETFLOW_PDF_CONVERTER_URL", v) do
    case URI.new(v) do
      {:ok, %URI{scheme: s, host: h, userinfo: nil, query: nil, fragment: nil}}
      when s in ["http", "https"] and is_binary(h) and h != "" ->
        {:ok, {:url, v}}

      _ ->
        :error
    end
  end

  defp value("LETFLOW_PDF_CONVERTER_TIMEOUT_MS", v), do: positive(:timeout_ms, v)
  defp value("LETFLOW_PDF_CONVERTER_MAX_INPUT_BYTES", v), do: positive(:max_input_bytes, v)
  defp value("LETFLOW_PDF_CONVERTER_MAX_OUTPUT_BYTES", v), do: positive(:max_output_bytes, v)
  defp value(_, _), do: :error

  defp positive(key, v) do
    case Integer.parse(v) do
      {n, ""} when n > 0 -> {:ok, {key, n}}
      _ -> :error
    end
  end
end

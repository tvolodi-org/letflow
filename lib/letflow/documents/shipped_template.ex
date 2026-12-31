defmodule Letflow.Documents.ShippedTemplate do
  @moduledoc """
  The forms the platform ships as a finished Word file (T-5358, design "templates for all
  documents" step 3): `priv/print_templates/<form>.docx`. Such a form has NO JSON layout. It is
  printed by filling the shipped file through the same engine as a company's own template
  (`FormTemplate.fill/5`), and the company downloads that file, changes it and uploads it back.
  Its names come from the print builder of the owning module (`print_names/1`, the keys
  `:fields` and `:signatures`); its languages are the two of the file, Russian and Kazakh.

  It prints as Word only while the Word-to-PDF converter is off (the default); with it on, the PDF
  is the filled Word file converted (T-5472, `Letflow.Documents.PdfConverter`).
  The files are compile-time data, like the JSON layouts.
  """

  @dir Path.expand(Path.join([__DIR__, "..", "..", "..", "priv", "print_templates"]))
  @files Path.wildcard(Path.join(@dir, "*.docx"))
  for f <- @files, do: @external_resource(f)
  @templates Map.new(@files, &{Path.basename(&1, ".docx"), File.read!(&1)})

  @langs ["ru", "kk"]

  @doc "The ids of the shipped templates, sorted."
  @spec forms() :: [String.t()]
  def forms, do: @templates |> Map.keys() |> Enum.sort()

  @doc "Whether the form is printed from a shipped Word file."
  @spec form?(term()) :: boolean()
  def form?(form), do: Map.has_key?(@templates, form)

  @doc "The bytes of the shipped file, or `:error`."
  @spec bytes(term()) :: {:ok, binary()} | :error
  def bytes(form), do: Map.fetch(@templates, form)

  @doc "The languages a shipped template prints in."
  @spec languages() :: [String.t()]
  def languages, do: @langs

  @doc false
  # The shipped file is platform data, not an upload: the virus scan does not judge it, so an
  # unavailable scanner does not stop the standard print.
  def scan(_bytes, _type), do: {:ok, :clean}
end

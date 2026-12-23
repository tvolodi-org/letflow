defmodule Letflow.Documents.PrintHeaders do
  @moduledoc """
  The two response headers of an official-form print (REQ-943): which layout the answer carries and
  the state of the company's own copy, both from `Letflow.Documents.FormPrint.build_marked/5`. The
  values are fixed words; a template name, text or byte never goes into a header (0089 D5,
  decision 0056 D9).
  """

  alias Letflow.Documents.FormPrint

  @layout_header "x-letflow-template-layout"
  @own_header "x-letflow-own-template"

  @spec layout_header() :: String.t()
  def layout_header, do: @layout_header

  @spec own_header() :: String.t()
  def own_header, do: @own_header

  @doc "Sets both response headers from the marks of a print."
  @spec put(Plug.Conn.t(), FormPrint.marks()) :: Plug.Conn.t()
  def put(%Plug.Conn{} = conn, %{layout: layout, own: own}) do
    conn
    |> Plug.Conn.put_resp_header(@layout_header, layout)
    |> Plug.Conn.put_resp_header(@own_header, own)
  end
end

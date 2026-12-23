defmodule Letflow.Documents.PrintHeadersTest do
  @moduledoc "REQ-943: the two headers of a print answer (PH1)."

  use ExUnit.Case, async: true

  alias Letflow.Documents.PrintHeaders

  @moduletag :unit

  test "PH1 PrintHeaders.put/2 sets exactly the two headers with the two words and nothing else" do
    before = Plug.Test.conn(:get, "/")
    conn = PrintHeaders.put(before, %{layout: "standard-fallback", own: "outdated"})

    assert conn.resp_headers -- before.resp_headers == [
             {"x-letflow-template-layout", "standard-fallback"},
             {"x-letflow-own-template", "outdated"}
           ]

    assert PrintHeaders.layout_header() == "x-letflow-template-layout"
    assert PrintHeaders.own_header() == "x-letflow-own-template"
  end
end

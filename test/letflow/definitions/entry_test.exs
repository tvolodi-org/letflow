defmodule Letflow.Definitions.EntryTest do
  @moduledoc """
  The shape of the definition attribute `entry` (T-3297, START-2a). Pure.
  """

  use ExUnit.Case, async: true

  alias Letflow.Definitions.Entry

  @label %{"en" => "Register tenant", "ru" => "Регистрация", "kk" => "Тіркеу"}

  defp graph(entry), do: %{"nodes" => [], "edges" => [], "entry" => entry}

  defp entry(overrides),
    do: Map.merge(%{"label" => @label, "group" => "platform"}, overrides)

  test "a graph without the key, or with null, declares no entry" do
    assert Entry.parse(%{"nodes" => [], "edges" => []}) == :none
    assert Entry.parse(graph(nil)) == :none
    assert Entry.violations(graph(nil)) == []
    assert Entry.parse(:not_a_map) == :none
  end

  test "a well-formed entry parses, and the permission hint is dropped" do
    hinted = graph(entry(%{"permission_hint" => "TenantsManage"}))

    assert Entry.parse(hinted) == {:ok, %{label: @label, group: "platform"}}
    assert Entry.violations(hinted) == []
  end

  for {title, entry} <- [
        {"not an object", "platform"},
        {"a list", []},
        {"no label", %{"group" => "platform"}},
        {"a plain string label", %{"label" => "Register", "group" => "platform"}},
        {"a language missing", %{"label" => %{"en" => "a", "ru" => "b"}, "group" => "platform"}},
        {"a fourth language",
         %{
           "label" => %{"en" => "a", "ru" => "b", "kk" => "c", "uz" => "d"},
           "group" => "platform"
         }},
        {"a blank text",
         %{"label" => %{"en" => "  ", "ru" => "b", "kk" => "c"}, "group" => "platform"}},
        {"a number as text",
         %{"label" => %{"en" => 1, "ru" => "b", "kk" => "c"}, "group" => "platform"}},
        {"a control character",
         %{"label" => %{"en" => "a\nb", "ru" => "b", "kk" => "c"}, "group" => "platform"}},
        {"no group", %{"label" => %{"en" => "a", "ru" => "b", "kk" => "c"}}},
        {"a group with a space",
         %{"label" => %{"en" => "a", "ru" => "b", "kk" => "c"}, "group" => "my group"}},
        {"a group with a trailing newline",
         %{"label" => %{"en" => "a", "ru" => "b", "kk" => "c"}, "group" => "platform\n"}},
        {"an unknown key",
         %{
           "label" => %{"en" => "a", "ru" => "b", "kk" => "c"},
           "group" => "platform",
           "permission" => "TenantsManage"
         }},
        {"a hint that is not a name",
         %{
           "label" => %{"en" => "a", "ru" => "b", "kk" => "c"},
           "group" => "platform",
           "permission_hint" => ["TenantsManage"]
         }}
      ] do
    test "refused: #{title}" do
      graph = graph(unquote(Macro.escape(entry)))

      assert {:error, [_ | _]} = Entry.parse(graph)
      assert [%{code: :definition_entry_invalid} | _] = Entry.violations(graph)
    end
  end

  test "the byte bounds: a label of 256 bytes and a group of 64 pass, one more is refused" do
    at_label = %{@label | "en" => String.duplicate("a", 256)}
    at_group = String.duplicate("g", 64)

    assert {:ok, _} = Entry.parse(graph(entry(%{"label" => at_label, "group" => at_group})))

    over_label = %{@label | "en" => String.duplicate("a", 257)}
    assert {:error, _} = Entry.parse(graph(entry(%{"label" => over_label})))
    assert {:error, _} = Entry.parse(graph(entry(%{"group" => at_group <> "g"})))

    assert {:error, _} =
             Entry.parse(graph(entry(%{"permission_hint" => String.duplicate("p", 65)})))
  end

  test "invalid UTF-8 and a huge text are refused without raising" do
    for bad <- [<<0xFF, 0xFE>>, String.duplicate("x", 5_000_000)] do
      assert {:error, _} = Entry.parse(graph(entry(%{"label" => %{@label | "kk" => bad}})))
    end
  end

  test "the messages echo no value of the definition" do
    violations =
      Entry.violations(graph(%{"label" => "CANARY-label", "group" => "CANARY group", "x" => 1}))

    refute inspect(violations) =~ "CANARY"
  end
end

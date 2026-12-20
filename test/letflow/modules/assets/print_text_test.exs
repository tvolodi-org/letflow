defmodule Letflow.Modules.Assets.PrintTextTest do
  @moduledoc """
  T-4734: the text helpers of the printed assets papers (`lib/letflow/modules/assets/print_text.ex`),
  shared by the acts, the count sheet and the official forms ДА-1 and ДА-3. They are the helpers
  of the code-built act layout (`document_print.ex`, gone since T-4734) and keep their behaviour:
  a number is the stored decimal text regrouped and never rounded, a time is the stored instant
  shifted by the offset the read gave.

  The file has no database and no clock: pure.
  """

  use ExUnit.Case, async: true

  alias Letflow.Modules.Assets.PrintText

  # The group separator of ru and kk is the no-break space (U+00A0), not a plain space.
  @nbsp "\u00A0"

  describe "text/1" do
    test "nil is the empty text, a binary is itself, anything else its string" do
      assert PrintText.text(nil) == ""
      assert PrintText.text("Note text") == "Note text"
      assert PrintText.text(42) == "42"
      assert PrintText.text(1.5) == "1.5"
    end
  end

  describe "number/2" do
    test "ru and kk group with the no-break space and a comma for the fraction" do
      assert PrintText.number("1234.500000000", :ru) == "1" <> @nbsp <> "234,5"
      assert PrintText.number("1234.500000000", :kk) == "1" <> @nbsp <> "234,5"
      assert PrintText.number("49360", :ru) == "49" <> @nbsp <> "360"
    end

    test "en groups with a comma and a dot for the fraction" do
      assert PrintText.number("1234.500000000", :en) == "1,234.5"
      assert PrintText.number("49360", :en) == "49,360"
    end

    test "the trailing zeros of the fraction are dropped and a value is never rounded" do
      assert PrintText.number("1234.500", :ru) == "1" <> @nbsp <> "234,5"
      assert PrintText.number("1234.000", :en) == "1,234"
      assert PrintText.number("0.000000001", :ru) == "0,000000001"
      assert PrintText.number("0.000000001", :en) == "0.000000001"
      assert PrintText.number("1.005", :en) == "1.005"
    end

    test "a negative value keeps its sign" do
      assert PrintText.number("-1234.5", :ru) == "-1" <> @nbsp <> "234,5"
      assert PrintText.number("-1234.5", :en) == "-1,234.5"
    end

    test "a value that is not a plain decimal is returned as stored" do
      assert PrintText.number("abc", :en) == "abc"
      assert PrintText.number("1.2.3", :en) == "1.2.3"
      assert PrintText.number("", :en) == ""
      assert PrintText.number(nil, :en) == ""
    end
  end

  describe "print_time/4" do
    test "nil is the empty text" do
      assert PrintText.print_time(nil, %{}, :issued_at, :ru) == ""
    end

    test "the stored instant is shifted by the offset of its own key and the offset is printed" do
      names = %{offsets: %{issued_at: 18_000}}

      assert PrintText.print_time("2026-11-04T05:00:00Z", names, :issued_at, :ru) ==
               "04-11-2026 10:00 (UTC+05:00)"

      assert PrintText.print_time("2026-11-04T05:00:00Z", names, :issued_at, :kk) ==
               "04-11-2026 10:00 (UTC+05:00)"

      assert PrintText.print_time("2026-11-04T05:00:00Z", names, :issued_at, :en) ==
               "2026-11-04 10:00 (UTC+05:00)"
    end

    test "a negative offset is printed with its sign" do
      names = %{offsets: %{event_time: -10_800}}

      assert PrintText.print_time("2026-11-04T05:00:00Z", names, :event_time, :ru) ==
               "04-11-2026 02:00 (UTC-03:00)"
    end

    test "a key without an offset is printed with the zero offset" do
      assert PrintText.print_time("2026-11-04T05:00:00Z", %{}, :issued_at, :ru) ==
               "04-11-2026 05:00 (UTC+00:00)"

      assert PrintText.print_time("2026-11-04T05:00:00Z", %{offsets: %{}}, :issued_at, :en) ==
               "2026-11-04 05:00 (UTC+00:00)"
    end

    test "a text that is not a time prints as stored" do
      assert PrintText.print_time("not a time", %{}, :issued_at, :ru) == "not a time"
      assert PrintText.print_time(42, %{}, :issued_at, :ru) == "42"
    end
  end
end

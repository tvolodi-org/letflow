defmodule Letflow.WordsTest do
  @moduledoc """
  HR build slice B4 (T-4432): the Russian words of an amount of tenge, of a date and of
  a gendered word (the design page of slice H3, section 6 and row B4 of section 9).

  Pure function, no tenant and no database: `async: true`.
  """

  use ExUnit.Case, async: true
  @moduletag :unit

  alias Letflow.Words

  describe "amount_in_words/1" do
    test "A1 the units below a thousand" do
      assert {:ok, "ноль"} = Words.amount_in_words(0)
      assert {:ok, "один"} = Words.amount_in_words(1)
      assert {:ok, "два"} = Words.amount_in_words(2)
      assert {:ok, "пять"} = Words.amount_in_words(5)
      assert {:ok, "девять"} = Words.amount_in_words(9)
      assert {:ok, "десять"} = Words.amount_in_words(10)
      assert {:ok, "одиннадцать"} = Words.amount_in_words(11)
      assert {:ok, "двенадцать"} = Words.amount_in_words(12)
      assert {:ok, "девятнадцать"} = Words.amount_in_words(19)
      assert {:ok, "двадцать"} = Words.amount_in_words(20)
      assert {:ok, "двадцать один"} = Words.amount_in_words(21)
      assert {:ok, "девяносто девять"} = Words.amount_in_words(99)
    end

    test "A2 the hundreds and the thousands" do
      assert {:ok, "сто"} = Words.amount_in_words(100)
      assert {:ok, "сто один"} = Words.amount_in_words(101)
      assert {:ok, "сто одиннадцать"} = Words.amount_in_words(111)
      assert {:ok, "двести"} = Words.amount_in_words(200)
      assert {:ok, "пятьсот"} = Words.amount_in_words(500)
      assert {:ok, "девятьсот девяносто девять"} = Words.amount_in_words(999)

      # a thousand is feminine: "одна тысяча", "две тысячи", "пять тысяч"
      assert {:ok, "одна тысяча"} = Words.amount_in_words(1_000)
      assert {:ok, "одна тысяча один"} = Words.amount_in_words(1_001)
      assert {:ok, "две тысячи"} = Words.amount_in_words(2_000)
      assert {:ok, "три тысячи"} = Words.amount_in_words(3_000)
      assert {:ok, "пять тысяч"} = Words.amount_in_words(5_000)
      assert {:ok, "одиннадцать тысяч"} = Words.amount_in_words(11_000)
      assert {:ok, "двадцать одна тысяча"} = Words.amount_in_words(21_000)
      assert {:ok, "сто тысяч"} = Words.amount_in_words(100_000)
      assert {:ok, "сто пятьдесят тысяч"} = Words.amount_in_words(150_000)
    end

    test "A3 the bigger scales" do
      assert {:ok, "один миллион"} = Words.amount_in_words(1_000_000)
      assert {:ok, "два миллиона"} = Words.amount_in_words(2_000_000)
      assert {:ok, "пять миллионов"} = Words.amount_in_words(5_000_000)
      assert {:ok, "один миллион пятьсот тысяч"} = Words.amount_in_words(1_500_000)
      assert {:ok, "двадцать один миллион"} = Words.amount_in_words(21_000_000)
      assert {:ok, "сто миллионов"} = Words.amount_in_words(100_000_000)
      assert {:ok, "два миллиарда"} = Words.amount_in_words(2_000_000_000)
      assert {:ok, "один триллион"} = Words.amount_in_words(1_000_000_000_000)

      assert {:ok, "сто двадцать три квадриллиона"} =
               Words.amount_in_words(123_000_000_000_000_000)
    end

    test "A4 a whole Decimal is written like its integer" do
      assert {:ok, "сто пятьдесят тысяч"} = Words.amount_in_words(Decimal.new("150000"))
      assert {:ok, "сто пятьдесят тысяч"} = Words.amount_in_words(Decimal.new("150000.00"))
      assert {:ok, "ноль"} = Words.amount_in_words(Decimal.new("0"))
    end

    test "A5 an amount that is not a whole number of tenge is refused" do
      assert {:error, :invalid_amount} = Words.amount_in_words(Decimal.new("150000.50"))
      assert {:error, :invalid_amount} = Words.amount_in_words(-1)
      assert {:error, :invalid_amount} = Words.amount_in_words(150_000.5)
      assert {:error, :invalid_amount} = Words.amount_in_words("150000")
      assert {:error, :invalid_amount} = Words.amount_in_words(nil)
      assert {:error, :invalid_amount} = Words.amount_in_words(Decimal.new("NaN"))
      assert {:error, :invalid_amount} = Words.amount_in_words(1_000_000_000_000_000_000)
    end
  end

  describe "date_in_words/1" do
    test "D1 a date reads as the day, the month in the genitive case and the year" do
      assert {:ok, "02 февраля 2026 года"} = Words.date_in_words(~D[2026-02-02])
      assert {:ok, "01 января 2026 года"} = Words.date_in_words(~D[2026-01-01])
      assert {:ok, "09 мая 2026 года"} = Words.date_in_words(~D[2026-05-09])
      assert {:ok, "31 декабря 2026 года"} = Words.date_in_words(~D[2026-12-31])
    end

    test "D2 the day keeps its leading zero" do
      assert {:ok, "01 февраля 2026 года"} = Words.date_in_words(~D[2026-02-01])
      assert {:ok, "09 февраля 2026 года"} = Words.date_in_words(~D[2026-02-09])
    end

    test "D3 a value that is not a Date is refused" do
      assert {:error, :invalid_date} = Words.date_in_words(~U[2026-02-02 00:00:00Z])
      assert {:error, :invalid_date} = Words.date_in_words("2026-02-02")
      assert {:error, :invalid_date} = Words.date_in_words(nil)
    end
  end

  describe "gender_form/3" do
    test "G1 the form of the gender of the card is picked" do
      assert {:ok, "гражданин"} = Words.gender_form(:male, "гражданин", "гражданинка")
      assert {:ok, "гражданинка"} = Words.gender_form(:female, "гражданин", "гражданинка")
      assert {:ok, "ознакомлен"} = Words.gender_form(:male, "ознакомлен", "ознакомлена")
      assert {:ok, "ознакомлена"} = Words.gender_form(:female, "ознакомлен", "ознакомлена")
    end

    test "G2 the gender of the card is a string, in any case" do
      assert {:ok, "гражданин"} = Words.gender_form("male", "гражданин", "гражданинка")
      assert {:ok, "гражданинка"} = Words.gender_form("female", "гражданин", "гражданинка")
      assert {:ok, "гражданин"} = Words.gender_form("Male", "гражданин", "гражданинка")
      assert {:ok, "гражданинка"} = Words.gender_form(" FEMALE ", "гражданин", "гражданинка")
    end

    test "G3 a gender that is not male or female is refused" do
      assert {:error, :unknown_gender} = Words.gender_form("other", "гражданин", "гражданинка")
      assert {:error, :unknown_gender} = Words.gender_form(nil, "гражданин", "гражданинка")
      assert {:error, :unknown_gender} = Words.gender_form(:unknown, "гражданин", "гражданинка")
    end

    test "G4 a form that is not a word is refused" do
      assert {:error, :invalid_word} = Words.gender_form(:male, nil, "гражданинка")
      assert {:error, :invalid_word} = Words.gender_form(:male, "гражданин", "")
      assert {:error, :invalid_word} = Words.gender_form(:male, "гражданин", 42)
    end
  end

  describe "Kazakh words (REQ-960 slice 3)" do
    test "K1 numbers" do
      assert {:ok, "нөл"} = Words.amount_in_words_kk(0)
      assert {:ok, "үш"} = Words.amount_in_words_kk(3)
      assert {:ok, "он бір"} = Words.amount_in_words_kk(11)
      assert {:ok, "жүз елу мың"} = Words.amount_in_words_kk(150_000)
      assert {:ok, "екі жүз қырық бес"} = Words.amount_in_words_kk(245)
      assert {:ok, "бір миллион екі мың жеті"} = Words.amount_in_words_kk(1_002_007)
      assert {:error, :invalid_amount} = Words.amount_in_words_kk(-1)
      assert {:error, :invalid_amount} = Words.amount_in_words_kk(1.5)
    end

    test "K2 a date" do
      assert {:ok, "2026 жылғы 02 ақпан"} = Words.date_in_words_kk(~D[2026-02-02])
      assert {:ok, "2026 жылғы 31 желтоқсан"} = Words.date_in_words_kk(~D[2026-12-31])
      assert {:error, :invalid_date} = Words.date_in_words_kk("2026-02-02")
    end
  end
end

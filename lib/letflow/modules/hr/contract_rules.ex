defmodule Letflow.Modules.Hr.ContractRules do
  @moduledoc """
  T-4433 (HR slice H3, build task B1; design `docs/bp/hr/h3-hiring.md` sections 3 and 5): the save
  rules of the labour contract (step 2). Pure: no database, no clock.

  `check/2` takes the contract attributes (string keys, as the HR routes hand them) and the
  application date of the same hiring process (`nil` when there is none) and answers
  `{:ok, warnings}` or `{:error, {:field_invalid, key}}` for the FIRST broken rule, so nothing is
  written and no number is consumed. Rules (each from the design's refusal table):

    * `kind` is `open_ended` or `fixed_term`; a fixed-term contract needs `end_date`, an
      open-ended one must not carry it (A-5)
    * `salary` is a positive amount (A-6); a text amount is read with `Decimal.parse/1`, and an
      amount of more than 15 significant digits is refused before any arithmetic
    * probation: `probation_months` is a whole number of months >= 1, or `nil`/`0` meaning "none".
      "None" needs a typed `probation_reason` and carries no dates; a length needs `probation_from`
      and `probation_to`, and `from` must not be later than `to` (processes.md 2.1)
    * `start_date` is not earlier than the application date (UAT assumption, to be confirmed by the
      process owner)

  A probation longer than 3 months is a WARNING (`"probation_over_3_months"`), never a refusal: the
  Labour Code limit was not read (UNVERIFIED, design section 5).
  """

  @max_amount_digits 15
  @warn_months 3

  @doc "Checks one contract; see the moduledoc."
  @spec check(term(), Date.t() | nil) ::
          {:ok, [String.t()]} | {:error, {:field_invalid, String.t()}}
  def check(attrs, application_date \\ nil)

  def check(attrs, application_date) when is_map(attrs) do
    with :ok <- check_kind(attrs),
         :ok <- check_salary(Map.get(attrs, "salary")),
         {:ok, start} <- date(attrs, "start_date", true),
         :ok <- check_term(attrs, start),
         :ok <- check_probation(attrs),
         :ok <- check_after_application(start, application_date) do
      {:ok, warnings(attrs)}
    end
  end

  def check(_attrs, _application_date), do: {:error, {:field_invalid, "body"}}

  defp check_kind(attrs) do
    case {Map.get(attrs, "kind"), blank?(Map.get(attrs, "end_date"))} do
      {"fixed_term", true} -> {:error, {:field_invalid, "end_date"}}
      {"fixed_term", false} -> :ok
      {"open_ended", false} -> {:error, {:field_invalid, "end_date"}}
      {"open_ended", true} -> :ok
      _ -> {:error, {:field_invalid, "kind"}}
    end
  end

  defp check_term(attrs, start) do
    case date(attrs, "end_date", false) do
      {:ok, nil} -> :ok
      {:ok, finish} -> if Date.compare(finish, start) == :lt, do: invalid("end_date"), else: :ok
      error -> error
    end
  end

  defp check_salary(value) do
    case to_decimal(value) do
      {:ok, d} -> if Decimal.positive?(d), do: :ok, else: invalid("salary")
      :error -> invalid("salary")
    end
  end

  # Byte bound first, then the digit bound, then the parse (INV-8).
  defp to_decimal(v) when is_integer(v), do: to_decimal(Integer.to_string(v))

  defp to_decimal(v) when is_binary(v) and byte_size(v) <= 40 do
    case Decimal.parse(v) do
      {%Decimal{coef: coef} = d, ""} when is_integer(coef) ->
        if digits(d) <= @max_amount_digits, do: {:ok, d}, else: :error

      _ ->
        :error
    end
  end

  defp to_decimal(_), do: :error

  defp digits(%Decimal{coef: coef}) when is_integer(coef),
    do: coef |> Integer.to_string() |> String.length()

  defp check_probation(attrs) do
    case months(Map.get(attrs, "probation_months")) do
      :error ->
        invalid("probation_months")

      {:ok, 0} ->
        cond do
          blank?(Map.get(attrs, "probation_reason")) -> invalid("probation_reason")
          not blank?(Map.get(attrs, "probation_from")) -> invalid("probation_from")
          not blank?(Map.get(attrs, "probation_to")) -> invalid("probation_to")
          true -> :ok
        end

      {:ok, _n} ->
        with {:ok, from} <- date(attrs, "probation_from", true),
             {:ok, to} <- date(attrs, "probation_to", true) do
          if Date.compare(from, to) == :gt, do: invalid("probation_to"), else: :ok
        end
    end
  end

  defp months(nil), do: {:ok, 0}
  defp months(n) when is_integer(n) and n >= 0 and n <= 600, do: {:ok, n}
  defp months(_), do: :error

  defp check_after_application(_start, nil), do: :ok

  defp check_after_application(start, %Date{} = applied),
    do: if(Date.compare(start, applied) == :lt, do: invalid("start_date"), else: :ok)

  defp warnings(attrs) do
    case months(Map.get(attrs, "probation_months")) do
      {:ok, n} when n > @warn_months -> ["probation_over_3_months"]
      _ -> []
    end
  end

  defp date(attrs, key, required?) do
    case Map.get(attrs, key) do
      nil ->
        if required?, do: invalid(key), else: {:ok, nil}

      "" ->
        if required?, do: invalid(key), else: {:ok, nil}

      %Date{} = d ->
        {:ok, d}

      v when is_binary(v) and byte_size(v) <= 10 ->
        case Date.from_iso8601(v) do
          {:ok, d} -> {:ok, d}
          _ -> invalid(key)
        end

      _ ->
        invalid(key)
    end
  end

  defp blank?(nil), do: true
  defp blank?(v) when is_binary(v), do: String.trim(v) == ""
  defp blank?(_), do: false

  defp invalid(key), do: {:error, {:field_invalid, key}}
end

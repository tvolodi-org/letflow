defmodule Letflow.Documents.FormTemplate.Facts do
  @moduledoc """
  The names of the facts a standard HR system holds that a company's own template may use beside
  the names of the form's own layout (owner direction of 27 Dec 2026): the facts of the company,
  of the employee of the form and, on the forms whose layout lists them (`"extra_names"`), of the
  document. One list for every form, no per-form code.

  A form offers the COMPANY names when its layout prints the company (`org_name` or `org_bin`) and
  the EMPLOYEE names when it prints a person (`employee`, `employees` or `iin`). A name the caller
  has no value for prints empty: the print of a caller who may not read a personal value (the
  director's print of an order) carries none.
  """

  @company ~w(company_legal_address company_bank_name company_bank_account company_email)
  @employee ~w(employee_personal_email employee_bank_name employee_bank_account
               employee_residence_address)

  @spec company_names() :: [String.t()]
  def company_names, do: @company

  @spec employee_names() :: [String.t()]
  def employee_names, do: @employee

  @doc "The extra names of a form: from the data names of its layout and the layout's own list."
  @spec for_layout([String.t()], [String.t()] | nil) :: [String.t()]
  def for_layout(data_names, listed) do
    company = if Enum.any?(data_names, &(&1 in ~w(org_name org_bin))), do: @company, else: []

    employee =
      if Enum.any?(data_names, &(&1 in ~w(employee employees iin))), do: @employee, else: []

    (company ++ employee ++ List.wrap(listed)) -- data_names
  end
end

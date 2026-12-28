defmodule Letflow.Documents.FormTemplate.Facts do
  @moduledoc """
  The names a company's own template may use beside the names of the form's own layout (owner
  direction of 27 Dec 2026, T-5364). The list belongs to the code that supplies the values, never
  to the layout file: the company's facts come from `Letflow.Documents.CompanyFacts`, the facts of
  the employee and of the document from the print builder of a module
  (`Letflow.Modules.Module.print_names/1`).

  A form offers the COMPANY names when its layout prints the company (`org_name` or `org_bin`),
  the same condition under which `CompanyFacts` adds the values. A name the caller has no value
  for prints empty: the print of a caller who may not read a personal value (the director's print
  of an order) carries none. One name per fact: an `older` name fills but is not listed.
  """
  alias Letflow.Documents.CompanyFacts
  alias Letflow.Modules.Catalog

  @type t :: %{
          extra: [String.t()],
          employee: [String.t()],
          older: [String.t()]
        }

  @doc "The extra names of a form, from the data names of its layout."
  @spec for_form(String.t(), [String.t()]) :: t()
  def for_form(form, data_names) do
    company =
      if Enum.any?(data_names, &(&1 in ~w(org_name org_bin))), do: CompanyFacts.names(), else: []

    module = Catalog.print_names(form)

    %{
      extra: Enum.uniq(company ++ module.employee ++ module.document) -- data_names,
      employee: module.employee,
      older: Enum.uniq(module.older) -- data_names
    }
  end
end

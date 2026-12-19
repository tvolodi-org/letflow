defmodule Letflow.Dictionaries.RowTest do
  @moduledoc """
  T-4745: the tenant row of a reference dictionary value (`dictionary_values`), the mirror test of
  `lib/letflow/dictionaries/row.ex`.

  ROW-1 the row carries the fields of the value model and a stored value is active by default.
  ROW-2 the table refuses a code that differs only in case inside one dictionary and allows the
  same code in another dictionary (the unique index of the migration backs the code rule).
  """

  use Letflow.DataCase, async: false

  alias Letflow.Dictionaries.Row
  alias Letflow.SodSupport, as: S

  defp row(t, attrs) do
    struct(
      Row,
      Map.merge(
        %{
          tenant_id: t.tenant_id,
          dictionary: "countries",
          code: "zz",
          name_kk: "К",
          name_ru: "Р",
          name_en: "E",
          sort: 1000
        },
        attrs
      )
    )
  end

  test "ROW-1 the row carries the value model and a stored value is active" do
    t = S.tenant!()

    assert %Row{active: true, changed_by: nil} = %Row{}

    saved = Repo.insert!(row(t, %{code: "aa"}), prefix: t.schema_name)

    assert saved.id
    assert saved.inserted_at
    assert saved.updated_at
    assert saved.active

    read = Repo.get_by!(Row, [dictionary: "countries", code: "aa"], prefix: t.schema_name)
    assert read.name_kk == "К"
    assert read.name_ru == "Р"
    assert read.name_en == "E"
    assert read.sort == 1000
    assert read.tenant_id == t.tenant_id
  end

  test "ROW-2 the table refuses a code that differs only in case inside one dictionary" do
    t = S.tenant!()
    Repo.insert!(row(t, %{code: "aa"}), prefix: t.schema_name)

    assert_raise Ecto.ConstraintError, fn ->
      Repo.insert!(row(t, %{code: "AA"}), prefix: t.schema_name)
    end

    # the same code in another dictionary is a different value
    Repo.insert!(row(t, %{dictionary: "education_levels", code: "AA"}), prefix: t.schema_name)
  end
end

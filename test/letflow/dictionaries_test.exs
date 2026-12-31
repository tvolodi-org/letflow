defmodule Letflow.DictionariesTest do
  @moduledoc """
  T-4745 (reference dictionaries, slice 1 of 3): the value model, the seed and the tenant scope.
  D-1 seed content, D-2 seed shape and idempotence, D-3 tenant value create/update/hide, D-4 system
  read-only, D-5 hidden stays readable, D-6 tenant isolation, D-7 code and name rules, D-8 audit line.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit.Entry
  alias Letflow.Dictionaries
  alias Letflow.Dictionaries.Seed
  alias Letflow.Repo
  alias Letflow.SodSupport, as: S

  defp actor, do: %{user_id: Ecto.UUID.generate(), trace_id: nil}
  defp names(s), do: %{"kk" => s <> " kk", "ru" => s <> " ru", "en" => s <> " en"}

  test "D-1 the four dictionaries carry the required system values, Kazakhstan first" do
    assert Enum.sort(Seed.dictionaries()) == Enum.sort(Dictionaries.names())
    t = S.tenant!()

    {:ok, countries} = Dictionaries.list(t.schema_name, "countries")
    assert %{code: "KZ", names: %{"en" => "Kazakhstan"}, origin: :system} = hd(countries)
    assert Enum.all?(countries, &(&1.version == Seed.version()))

    {:ok, docs} = Dictionaries.list(t.schema_name, "legal_document_types")
    assert length(docs) == 6
    {:ok, orgs} = Dictionaries.list(t.schema_name, "state_organizations")
    assert length(orgs) == 3
    {:ok, edu} = Dictionaries.list(t.schema_name, "education_levels")
    assert Enum.map(edu, & &1.code) |> Enum.take(1) == ["secondary"]
    assert length(edu) == 6
  end

  test "D-2 the seed is well formed, stable on re-read and stores nothing in a tenant" do
    t = S.tenant!()

    for d <- Dictionaries.names() do
      codes = Enum.map(Seed.values(d), &String.downcase(&1.code))
      assert codes == Enum.uniq(codes)
      assert Enum.all?(Seed.values(d), &(Map.keys(&1.names) |> Enum.sort() == ["en", "kk", "ru"]))
    end

    assert Dictionaries.list(t.schema_name, "countries") ==
             Dictionaries.list(t.schema_name, "countries")

    assert Repo.all(Dictionaries.Row, prefix: t.schema_name) == []
  end

  test "D-3 create, update and hide a tenant value; a tenant value survives the seed read" do
    t = S.tenant!()

    assert {:ok, %{code: "ZZ", origin: :tenant, active: true, version: nil, sort: 1000}} =
             Dictionaries.create(
               t.schema_name,
               "countries",
               %{"code" => "ZZ", "names" => names("Zed")},
               actor()
             )

    assert {:ok, %{sort: 5, names: %{"en" => "Zed2 en"}}} =
             Dictionaries.update(
               t.schema_name,
               "countries",
               "ZZ",
               %{"sort" => 5, "names" => names("Zed2")},
               actor()
             )

    {:ok, list} = Dictionaries.list(t.schema_name, "countries")
    assert Enum.any?(list, &(&1.code == "ZZ"))
    assert Enum.any?(list, &(&1.code == "KZ"))
  end

  test "D-4 a system value is never writable and its code is never reused" do
    t = S.tenant!()

    assert {:error, :system_value_read_only} =
             Dictionaries.update(t.schema_name, "countries", "KZ", %{"active" => false}, actor())

    assert {:error, {:value_code_taken, "code"}} =
             Dictionaries.create(
               t.schema_name,
               "countries",
               %{"code" => "kz", "names" => names("x")},
               actor()
             )

    assert {:ok, %{active: true}} = Dictionaries.get(t.schema_name, "countries", "KZ")
  end

  test "D-5 a hidden value leaves the default list, stays in the all list and stays readable" do
    t = S.tenant!()

    {:ok, _} =
      Dictionaries.create(
        t.schema_name,
        "state_organizations",
        %{"code" => "x1", "names" => names("X")},
        actor()
      )

    {:ok, %{active: false}} =
      Dictionaries.update(
        t.schema_name,
        "state_organizations",
        "x1",
        %{"active" => false},
        actor()
      )

    {:ok, active} = Dictionaries.list(t.schema_name, "state_organizations")
    refute Enum.any?(active, &(&1.code == "x1"))
    {:ok, all} = Dictionaries.list(t.schema_name, "state_organizations", all: true)
    assert Enum.any?(all, &(&1.code == "x1"))

    assert {:ok, %{code: "x1", active: false, names: %{"ru" => "X ru"}}} =
             Dictionaries.get(t.schema_name, "state_organizations", "x1")
  end

  test "D-6 tenant isolation: a value of tenant A is absent for tenant B" do
    a = S.tenant!()
    b = S.tenant!()

    {:ok, _} =
      Dictionaries.create(
        a.schema_name,
        "education_levels",
        %{"code" => "mba", "names" => names("MBA")},
        actor()
      )

    assert {:ok, %{code: "mba"}} = Dictionaries.get(a.schema_name, "education_levels", "mba")

    assert {:error, {:value_not_found, _}} =
             Dictionaries.get(b.schema_name, "education_levels", "mba")

    {:ok, list_b} = Dictionaries.list(b.schema_name, "education_levels", all: true)
    refute Enum.any?(list_b, &(&1.code == "mba"))

    assert {:error, {:value_not_found, _}} =
             Dictionaries.update(
               b.schema_name,
               "education_levels",
               "mba",
               %{"sort" => 1},
               actor()
             )

    # B may add the same code: the codes are per tenant.
    assert {:ok, _} =
             Dictionaries.create(
               b.schema_name,
               "education_levels",
               %{"code" => "mba", "names" => names("B")},
               actor()
             )
  end

  test "D-7 rules: unknown dictionary, bad code, bad names, bad sort, unknown keys, hostile text" do
    t = S.tenant!()
    p = t.schema_name
    good = names("n")

    assert {:error, {:dictionary_unknown, _}} = Dictionaries.list(p, "nope")

    assert {:error, {:dictionary_unknown, _}} =
             Dictionaries.create(p, "nope", %{"code" => "a", "names" => good}, actor())

    for code <- ["", " a", "a b", "a\n", String.duplicate("a", 33), "';drop", 5, nil] do
      assert {:error, {:value_code_invalid, "code"}} =
               Dictionaries.create(p, "countries", %{"code" => code, "names" => good}, actor())
    end

    for bad <- [
          %{"kk" => "a", "ru" => "b"},
          Map.put(good, "de", "x"),
          Map.put(good, "en", ""),
          Map.put(good, "en", String.duplicate("x", 201)),
          Map.put(good, "en", 5),
          "x"
        ] do
      assert {:error, {:value_names_invalid, "names"}} =
               Dictionaries.create(p, "countries", %{"code" => "ok1", "names" => bad}, actor())
    end

    assert {:error, {:value_sort_invalid, "sort"}} =
             Dictionaries.create(
               p,
               "countries",
               %{"code" => "ok1", "names" => good, "sort" => -1},
               actor()
             )

    assert {:error, {:value_body_invalid, _}} =
             Dictionaries.create(
               p,
               "countries",
               %{"code" => "ok1", "names" => good, "origin" => "system"},
               actor()
             )

    assert {:ok, _} =
             Dictionaries.create(p, "countries", %{"code" => "ok1", "names" => good}, actor())

    assert {:error, {:value_code_taken, _}} =
             Dictionaries.create(p, "countries", %{"code" => "OK1", "names" => good}, actor())

    assert {:error, {:value_body_invalid, "active"}} =
             Dictionaries.update(p, "countries", "ok1", %{"active" => "no"}, actor())

    assert {:error, {:value_body_invalid, _}} =
             Dictionaries.update(p, "countries", "ok1", %{"code" => "zz"}, actor())
  end

  test "D-8 each saved change writes one audit line; an equal update writes none" do
    t = S.tenant!()
    p = t.schema_name

    count = fn ->
      Repo.aggregate(from(a in Entry, where: a.action == "dictionary_value.changed"), :count,
        prefix: p
      )
    end

    {:ok, _} =
      Dictionaries.create(p, "countries", %{"code" => "aud", "names" => names("a")}, actor())

    assert count.() == 1
    {:ok, _} = Dictionaries.update(p, "countries", "aud", %{"sort" => 1000}, actor())
    assert count.() == 1
    {:ok, _} = Dictionaries.update(p, "countries", "aud", %{"active" => false}, actor())
    assert count.() == 2
  end

  test "T-5451 a NUL byte in a name is refused, not a 500" do
    t = S.tenant!()
    bad = %{"code" => "X1", "names" => Map.put(names("x"), "en", "a" <> <<0>>)}

    assert {:error, {:value_names_invalid, "names"}} =
             Dictionaries.create(t.schema_name, "countries", bad, actor())

    assert Repo.all(Dictionaries.Row, prefix: t.schema_name) == []
  end
end

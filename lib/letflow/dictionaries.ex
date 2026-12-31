defmodule Letflow.Dictionaries do
  @moduledoc """
  T-4745 (reference dictionaries, slice 1 of 3): the value model of the platform's reference
  dictionaries `countries`, `legal_document_types`, `state_organizations` and `education_levels`.

  A value has a stable `code` (never reused), names in `kk`, `ru` and `en`, an `origin`, an `active` flag,
  a `sort` number and, for a system value, the seed `version`.

    * `origin: :system` values are the versioned seed (`Letflow.Dictionaries.Seed`): they exist once, every
      tenant reads them, and nothing writes them (`{:error, :system_value_read_only}`).
    * `origin: :tenant` values are rows of the tenant table `dictionary_values` (tenant schema, INV-1):
      only their own tenant sees them. A hidden (`active: false`) tenant value stays readable by code, so an
      old record that holds it still shows its name; a list shows active values unless asked for all.

  A tenant code never equals a system code of the same dictionary (case-insensitive) or another tenant
  code, so a code means one thing. Writers take a per-tenant advisory lock (the code check reads the
  table); each saved change writes one audit line (`dictionary_value.changed`). The tenant comes only
  from `prefix`; no function takes a tenant identifier from input (INV-1, INV-10). Nothing is raw SQL
  except the advisory lock call, whose parameter is bound (INV-7).

  Refusals are `{:error, {reason, field}}` (reasons `dictionary_unknown`, `value_not_found`,
  `value_code_invalid`, `value_code_taken`, `value_names_invalid`, `value_sort_invalid`,
  `value_body_invalid`) or `{:error, :system_value_read_only}`.
  """

  import Ecto.Query, only: [from: 2]

  alias Ecto.Multi
  alias Letflow.Audit
  alias Letflow.Dictionaries.Row
  alias Letflow.Dictionaries.Seed
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @names ["countries", "legal_document_types", "state_organizations", "education_levels"]
  @langs ["kk", "ru", "en"]
  @name_max 200
  @sort_default 1000
  @sort_max 100_000

  @type value :: %{
          dictionary: String.t(),
          code: String.t(),
          names: %{String.t() => String.t()},
          sort: integer(),
          origin: :system | :tenant,
          active: boolean(),
          version: pos_integer() | nil
        }

  @doc "The four dictionary codes."
  @spec names() :: [String.t()]
  def names, do: @names

  @doc """
  Where a dictionary is used (T-4788): `fields` lists every `:dictionary_fields` declaration of the
  registered module manifests that names it (`module`, `entity_type`, `field`), ordered by module,
  entity type and field; `countries` lists the codes of the dictionary's SYSTEM values when it is the
  `countries` dictionary (a system value of another dictionary is not bound to a country), else `[]`.
  Reads compiled manifests and the seed only: no tenant data, so it takes no prefix.
  """
  @spec usage(term()) ::
          {:ok, %{fields: [map()], countries: [String.t()]}} | {:error, {atom(), String.t()}}
  def usage(dictionary), do: usage_in(dictionary, Letflow.Modules.Catalog.all_manifests())

  @doc "Pure form of `usage/1` over a manifest list."
  @spec usage_in(term(), [map()]) ::
          {:ok, %{fields: [map()], countries: [String.t()]}} | {:error, {atom(), String.t()}}
  def usage_in(dictionary, manifests) do
    with :ok <- check_dictionary(dictionary) do
      fields =
        for manifest <- manifests,
            %{dictionary: ^dictionary} = decl <- Map.get(manifest, :dictionary_fields, []) do
          %{module: manifest.id, entity_type: decl.entity_type, field: decl.field}
        end
        |> Enum.sort_by(&{&1.module, &1.entity_type, &1.field})

      countries =
        if dictionary == "countries",
          do: dictionary |> Seed.values() |> Enum.map(& &1.code),
          else: []

      {:ok, %{fields: fields, countries: countries}}
    end
  end

  @doc "The values of a dictionary; active ones only unless `all: true`. Ordered by `sort`, then by code: a tenant value sorts where its own `sort` puts it, so a system value is not always first."
  @spec list(String.t(), term(), keyword()) :: {:ok, [value()]} | {:error, {atom(), String.t()}}
  def list(prefix, dictionary, opts \\ []) do
    with :ok <- check_dictionary(dictionary) do
      all? = Keyword.get(opts, :all, false) == true

      values =
        (Seed.values(dictionary) ++ tenant_values(prefix, dictionary))
        |> Enum.filter(&(all? or &1.active))
        |> Enum.sort_by(&{&1.sort, String.downcase(&1.code)})

      {:ok, values}
    end
  end

  @doc "One value by code, hidden values included (an old record may hold it)."
  @spec get(String.t(), term(), term()) :: {:ok, value()} | {:error, {atom(), String.t()}}
  def get(prefix, dictionary, code) do
    with :ok <- check_dictionary(dictionary) do
      case find(prefix, dictionary, code) do
        nil -> {:error, {:value_not_found, "code"}}
        value -> {:ok, value}
      end
    end
  end

  @doc "Adds a tenant value: body keys `code`, `names` (`kk`, `ru`, `en`), optional `sort`."
  @spec create(String.t(), term(), term(), map()) :: {:ok, value()} | {:error, term()}
  def create(prefix, dictionary, body, %{user_id: _} = actor) do
    with :ok <- check_dictionary(dictionary),
         {:ok, body} <- check_body(body, ["code", "names", "sort"]),
         {:ok, code} <- check_code(Map.get(body, "code")),
         {:ok, names} <- check_names(Map.get(body, "names")),
         {:ok, sort} <- check_sort(Map.get(body, "sort", @sort_default)) do
      transact(prefix, fn ->
        if find(prefix, dictionary, code) do
          Repo.rollback({:value_code_taken, "code"})
        else
          row = insert!(prefix, dictionary, code, names, sort, actor)
          audit!(prefix, row, nil, item(row), actor)
          item(row)
        end
      end)
    end
  end

  @doc "Changes a tenant value: body keys `names`, `sort`, `active` (hide = `active: false`)."
  @spec update(String.t(), term(), term(), term(), map()) :: {:ok, value()} | {:error, term()}
  def update(prefix, dictionary, code, body, %{user_id: _} = actor) do
    with :ok <- check_dictionary(dictionary),
         {:ok, body} <- check_body(body, ["names", "sort", "active"]) do
      transact(prefix, fn -> do_update(prefix, dictionary, code, body, actor) end)
    end
  end

  # --- write ---

  defp do_update(prefix, dictionary, code, body, actor) do
    case find(prefix, dictionary, code) do
      nil ->
        Repo.rollback({:value_not_found, "code"})

      %{origin: :system} ->
        Repo.rollback(:system_value_read_only)

      old ->
        row = Repo.get_by!(Row, [dictionary: dictionary, code: old.code], prefix: prefix)

        case changes(body, row) do
          {:ok, changes} when changes == %{} ->
            old

          {:ok, changes} ->
            saved =
              row
              |> Ecto.Changeset.change(Map.put(changes, :changed_by, actor.user_id))
              |> Repo.update!(prefix: prefix)

            audit!(prefix, saved, old, item(saved), actor)
            item(saved)

          {:error, reason} ->
            Repo.rollback(reason)
        end
    end
  end

  defp changes(body, row) do
    Enum.reduce_while(body, {:ok, %{}}, fn
      {"names", v}, {:ok, acc} ->
        case check_names(v) do
          {:ok, n} -> {:cont, {:ok, put_changed(acc, row, name_fields(n))}}
          err -> {:halt, err}
        end

      {"sort", v}, {:ok, acc} ->
        case check_sort(v) do
          {:ok, s} -> {:cont, {:ok, put_changed(acc, row, %{sort: s})}}
          err -> {:halt, err}
        end

      {"active", v}, {:ok, acc} when is_boolean(v) ->
        {:cont, {:ok, put_changed(acc, row, %{active: v})}}

      {"active", _}, _ ->
        {:halt, {:error, {:value_body_invalid, "active"}}}
    end)
  end

  defp put_changed(acc, row, fields) do
    Enum.reduce(fields, acc, fn {k, v}, a ->
      if Map.fetch!(row, k) == v, do: a, else: Map.put(a, k, v)
    end)
  end

  defp insert!(prefix, dictionary, code, names, sort, actor) do
    {:ok, tenant_id} = TenantProvisioning.tenant_id_for_schema_name(prefix)

    struct(
      Row,
      Map.merge(name_fields(names), %{
        tenant_id: tenant_id,
        dictionary: dictionary,
        code: code,
        sort: sort,
        active: true,
        changed_by: actor.user_id
      })
    )
    |> Repo.insert!(prefix: prefix)
  end

  defp audit!(prefix, row, old, new, actor) do
    {:ok, _} =
      Multi.new()
      |> Audit.append_multi(
        :audit,
        %{
          actor_id: actor.user_id,
          action: "dictionary_value.changed",
          resource_type: "dictionary_value",
          resource_id: row.id,
          before_state: old && audit_state(old),
          after_state: audit_state(new),
          trace_id: Map.get(actor, :trace_id)
        },
        prefix
      )
      |> Repo.transaction()

    :ok
  end

  defp audit_state(v),
    do: %{
      "dictionary" => v.dictionary,
      "code" => v.code,
      "names" => v.names,
      "sort" => v.sort,
      "active" => v.active
    }

  # One writer at a time per tenant: the code-taken check reads the table.
  defp transact(prefix, fun) do
    Repo.transaction(fn ->
      Repo.query!("SELECT pg_advisory_xact_lock(hashtext($1))", ["dictionary_values:" <> prefix])
      fun.()
    end)
  end

  # --- read ---

  defp find(prefix, dictionary, code) when is_binary(code) do
    down = String.downcase(code)

    Enum.find(
      Seed.values(dictionary) ++ tenant_values(prefix, dictionary),
      &(String.downcase(&1.code) == down)
    )
  end

  defp find(_prefix, _dictionary, _code), do: nil

  defp tenant_values(prefix, dictionary) do
    from(r in Row, where: r.dictionary == ^dictionary)
    |> Repo.all(prefix: prefix)
    |> Enum.map(&item/1)
  end

  defp item(%Row{} = r) do
    %{
      dictionary: r.dictionary,
      code: r.code,
      names: %{"kk" => r.name_kk, "ru" => r.name_ru, "en" => r.name_en},
      sort: r.sort,
      origin: :tenant,
      active: r.active,
      version: nil
    }
  end

  defp name_fields(%{"kk" => kk, "ru" => ru, "en" => en}),
    do: %{name_kk: kk, name_ru: ru, name_en: en}

  # --- checks (byte bound first, SF-01) ---

  defp check_dictionary(d) when is_binary(d) and d in @names, do: :ok
  defp check_dictionary(_), do: {:error, {:dictionary_unknown, "dictionary"}}

  defp check_body(%{} = body, allowed) do
    cond do
      body == %{} -> {:error, {:value_body_invalid, "body"}}
      Enum.any?(Map.keys(body), &(&1 not in allowed)) -> {:error, {:value_body_invalid, "body"}}
      true -> {:ok, body}
    end
  end

  defp check_body(_, _), do: {:error, {:value_body_invalid, "body"}}

  defp check_code(c) when is_binary(c) and byte_size(c) <= 32 do
    if Regex.match?(~r/\A[A-Za-z0-9][A-Za-z0-9_-]{0,31}\z/, c),
      do: {:ok, c},
      else: {:error, {:value_code_invalid, "code"}}
  end

  defp check_code(_), do: {:error, {:value_code_invalid, "code"}}

  defp check_names(%{} = names) do
    if Enum.sort(Map.keys(names)) == Enum.sort(@langs) and
         Enum.all?(Map.values(names), &name_ok?/1),
       do: {:ok, Map.new(names, fn {k, v} -> {k, String.trim(v)} end)},
       else: {:error, {:value_names_invalid, "names"}}
  end

  defp check_names(_), do: {:error, {:value_names_invalid, "names"}}

  defp name_ok?(v) when is_binary(v) and byte_size(v) <= @name_max * 4 do
    t = String.trim(v)
    # A NUL byte cannot be stored (INV-8, T-5451).
    String.valid?(t) and t != "" and not String.contains?(t, <<0>>) and
      String.length(t) <= @name_max
  end

  defp name_ok?(_), do: false

  defp check_sort(s) when is_integer(s) and s >= 0 and s <= @sort_max, do: {:ok, s}
  defp check_sort(_), do: {:error, {:value_sort_invalid, "sort"}}
end

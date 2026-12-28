defmodule Letflow.Documents.TemplateConstants do
  @moduledoc """
  The company's template constants (T-5365, design T-5359 part b): a name and its value, typed
  once, that every company copy of an official form can print. Each constant has a plain value
  and a Kazakh and a Russian one; an empty cell counts as not set and never hides a system value.

  A name is lower-case Latin letters, digits and `_`, at most 60 characters, unique in the
  tenant. No dot: `.kk` / `.ru` come from the columns, so a constant can never hide a `legal.*`,
  `sig.*` or table-line name. A constant is text the administrator typed: it reads nothing of a
  card, so it never widens who can read a card value.

  Managed with the permission of the official forms (`:OfficialFormTemplatesManage`, the routes
  of `Letflow.Routers.Documents`); no new permission. Every write leaves one audit row that holds
  the NAME only, never a value.
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Audit
  alias Letflow.Documents.FormPrint
  alias Letflow.Documents.FormTemplate.Keys
  alias Letflow.Documents.TemplateConstant
  alias Letflow.Repo
  alias Letflow.TenantProvisioning

  @max_constants 200
  @max_value_length 500
  # The byte bound is checked before any per-character work (INV-8).
  @max_value_bytes @max_value_length * 4
  @max_name_bytes 60
  @name ~r/\A[a-z0-9_]{1,60}\z/
  @value_fields ["value", "value_kk", "value_ru"]

  @type error ::
          {:error, :not_found}
          | {:error, {:invalid, String.t(), atom()}}
          | {:error, {:unprocessable, :invalid_actor}}

  @doc "The most constants one company may hold."
  @spec max_constants() :: pos_integer()
  def max_constants, do: @max_constants

  @doc "Every constant of the company, by name."
  @spec list(String.t()) :: [%TemplateConstant{}]
  def list(prefix) when is_binary(prefix),
    do: Repo.all(from(c in TemplateConstant, order_by: c.name), prefix: prefix)

  @doc """
  The constants as the filler reads them: `name => %{"value" => v | nil, "value_kk" => ..,
  "value_ru" => ..}`.
  """
  @spec for_print(String.t()) :: %{String.t() => %{String.t() => String.t() | nil}}
  def for_print(prefix) when is_binary(prefix) do
    Map.new(list(prefix), fn c ->
      {c.name, %{"value" => c.value, "value_kk" => c.value_kk, "value_ru" => c.value_ru}}
    end)
  end

  @doc "Every plain name any shipped form fills from the system: a constant of that name replaces it."
  @spec system_names() :: MapSet.t(String.t())
  def system_names do
    Enum.reduce(FormPrint.forms(), MapSet.new(), fn form, acc ->
      {:ok, keys} = Keys.for_form(form)

      Enum.reduce(keys.data ++ keys.extra ++ keys.older, acc, &MapSet.put(&2, &1))
    end)
  end

  @spec create(String.t(), map(), term()) :: {:ok, %TemplateConstant{}} | error()
  def create(prefix, attrs, actor_id) when is_binary(prefix) and is_map(attrs) do
    with {:ok, actor_id} <- actor(actor_id),
         {:ok, fields} <- validate(attrs),
         {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix) do
      transaction(prefix, fn ->
        if Repo.aggregate(TemplateConstant, :count, prefix: prefix) >= @max_constants,
          do: Repo.rollback({:invalid, "name", :too_many})

        free_name(prefix, fields.name, nil)
        now = DateTime.utc_now()

        row =
          Repo.insert!(
            struct(
              %TemplateConstant{
                id: Ecto.UUID.generate(),
                tenant_id: tenant_id,
                created_by: actor_id,
                updated_by: actor_id,
                inserted_at: now,
                updated_at: now
              },
              fields
            ),
            prefix: prefix
          )

        write_event("created", prefix, row.id, actor_id, nil, row.name)
        row
      end)
    end
  end

  @doc "Replaces the name and the three values: a cell that is left out is cleared."
  @spec update(String.t(), term(), map(), term()) :: {:ok, %TemplateConstant{}} | error()
  def update(prefix, id, attrs, actor_id) when is_binary(prefix) and is_map(attrs) do
    with {:ok, actor_id} <- actor(actor_id),
         {:ok, id} <- cast_id(id),
         {:ok, fields} <- validate(attrs),
         {:ok, _tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix) do
      transaction(prefix, fn ->
        row = Repo.get(TemplateConstant, id, prefix: prefix) || Repo.rollback(:not_found)
        free_name(prefix, fields.name, row.id)

        changes = Map.merge(fields, %{updated_by: actor_id, updated_at: DateTime.utc_now()})

        updated =
          Repo.update!(Ecto.Changeset.change(row, changes), prefix: prefix)

        write_event("updated", prefix, row.id, actor_id, row.name, updated.name)
        updated
      end)
    end
  end

  @spec delete(String.t(), term(), term()) :: :ok | error()
  def delete(prefix, id, actor_id) when is_binary(prefix) do
    with {:ok, actor_id} <- actor(actor_id),
         {:ok, id} <- cast_id(id),
         {:ok, _tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, _} <-
           transaction(prefix, fn ->
             row = Repo.get(TemplateConstant, id, prefix: prefix) || Repo.rollback(:not_found)
             Repo.delete!(row, prefix: prefix)
             write_event("deleted", prefix, row.id, actor_id, row.name, nil)
             row
           end) do
      :ok
    end
  end

  # One writer at a time per tenant, so the cap and the name check hold.
  defp transaction(prefix, fun) do
    Repo.transaction(fn ->
      Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
        prefix <> ":official_form_constants"
      ])

      fun.()
    end)
    |> case do
      {:ok, row} -> {:ok, row}
      {:error, reason} -> {:error, reason}
    end
  end

  defp free_name(prefix, name, own_id) do
    case Repo.get_by(TemplateConstant, [name: name], prefix: prefix) do
      nil -> :ok
      %{id: ^own_id} -> :ok
      _ -> Repo.rollback({:invalid, "name", :name_taken})
    end
  end

  defp validate(attrs) do
    with {:ok, name} <- name(Map.get(attrs, "name")) do
      Enum.reduce_while(@value_fields, {:ok, %{name: name}}, fn field, {:ok, acc} ->
        case value(Map.get(attrs, field)) do
          {:ok, v} -> {:cont, {:ok, Map.put(acc, String.to_existing_atom(field), v)}}
          {:error, code} -> {:halt, {:error, {:invalid, field, code}}}
        end
      end)
    end
  end

  defp name(name) when is_binary(name) and byte_size(name) <= @max_name_bytes do
    if Regex.match?(@name, name),
      do: {:ok, name},
      else: {:error, {:invalid, "name", :invalid_name}}
  end

  defp name(_), do: {:error, {:invalid, "name", :invalid_name}}

  defp value(nil), do: {:ok, nil}

  defp value(v) when is_binary(v) and byte_size(v) <= @max_value_bytes do
    cond do
      not String.valid?(v) -> {:error, :invalid_value}
      String.length(v) > @max_value_length -> {:error, :too_long}
      true -> {:ok, blank_to_nil(String.trim(FormPrint.clean(v)))}
    end
  end

  defp value(v) when is_binary(v), do: {:error, :too_long}
  defp value(_), do: {:error, :invalid_value}

  defp blank_to_nil(""), do: nil
  defp blank_to_nil(v), do: v

  defp actor(actor) when is_binary(actor) do
    case Ecto.UUID.cast(actor) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, {:unprocessable, :invalid_actor}}
    end
  end

  defp actor(_), do: {:error, {:unprocessable, :invalid_actor}}

  defp cast_id(id) when is_binary(id) do
    case Ecto.UUID.cast(id) do
      {:ok, uuid} -> {:ok, uuid}
      :error -> {:error, :not_found}
    end
  end

  defp cast_id(_), do: {:error, :not_found}

  # Names only: no value of a constant reaches the audit trail.
  defp write_event(kind, prefix, id, actor_id, before_name, after_name) do
    entry = %{
      actor_id: actor_id,
      action: "document.official_form_constant_" <> kind,
      resource_type: "official_form_constant",
      resource_id: id,
      before_state: before_name && %{"name" => before_name},
      after_state: after_name && %{"name" => after_name}
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _entry} -> :ok
      {:error, reason} -> Repo.rollback(reason)
    end
  end
end

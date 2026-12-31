defmodule Letflow.TimeCodes do
  @moduledoc """
  HR slice 5 (T-4400, D-268): the tenant's table that gives every system kind of time
  (`Letflow.TimeCodes.Kinds`) its own short code, a legend and two flags.

  The system stores and works with the KIND; a code is only how a kind is written. Only rows the tenant
  edited are stored (`Letflow.TimeCodes.Row`); `table/1` merges them over the default of the tenant's
  country (`settings["country"]`, else KZ), so a tenant that never touched the table, and an existing
  tenant, need no backfill. The tenant comes only from `prefix` (INV-1).

  Rules of a row (each refusal is `{:error, {reason, field}}`, naming the field):

    * the kind is a system kind - `time_kind_unknown` (`kind`);
    * the code is empty, the word `hours` (only while the kind counts as worked), or 1 to 4 letters or
      digits that are not all digits - `time_code_invalid` (`code`);
    * no two kinds carry the same code, case-insensitive; `hours` may repeat - `time_code_taken`
      (`code`; the third element names the other kind);
    * the legend is at most 200 characters - `time_legend_too_long` (`legend`);
    * "in totals" needs a code - `time_code_required_for_totals` (`in_totals`).

  Every saved change or reset writes a change-log line (`time_code.changed`: who, kind, old and new
  values). A PUT equal to the effective row writes nothing. Nothing is masked or encrypted (D-277).
  Read functions for H5/H6: `code_for/2`, `legend_for/2`, `missing/2`, `snapshot/1`.
  """

  import Ecto.Query, only: [from: 2]

  alias Ecto.Multi
  alias Letflow.Audit
  alias Letflow.CountryPack
  alias Letflow.Identity
  alias Letflow.Repo
  alias Letflow.TenantProvisioning
  alias Letflow.TimeCodes.Kinds
  alias Letflow.TimeCodes.Row

  @hours "hours"
  @legend_max 200
  @fields [:code, :legend, :counts_as_worked, :in_totals]

  @type error :: {atom(), String.t()} | {:time_code_taken, String.t(), String.t()}

  @type item :: %{
          kind: String.t(),
          code: String.t() | nil,
          legend: String.t() | nil,
          counts_as_worked: boolean(),
          in_totals: boolean(),
          source: :default | :tenant
        }

  @doc "The table: every system kind, the stored row over the country default."
  @spec table(String.t()) :: [item()]
  def table(prefix) do
    defaults = Kinds.defaults(country(prefix))
    stored = Map.new(Repo.all(Row, prefix: prefix), &{&1.kind, &1})

    for kind <- Kinds.all() do
      case Map.get(stored, kind) do
        nil -> Map.put(Map.fetch!(defaults, kind), :kind, kind) |> Map.put(:source, :default)
        row -> item(row)
      end
    end
  end

  @doc "Saves the row of a kind from `body` (keys `code`, `legend`, `counts_as_worked`, `in_totals`)."
  @spec put_row(String.t(), term(), term(), map()) :: {:ok, item()} | {:error, error()}
  def put_row(prefix, kind, body, %{user_id: _} = actor) when is_map(body) do
    with :ok <- check_kind(kind) do
      transact(prefix, fn -> do_put(prefix, kind, body, actor) end)
    end
  end

  def put_row(_prefix, _kind, _body, _actor), do: {:error, {:time_code_invalid, "body"}}

  @doc "Removes the stored row of a kind: it reads the country default again."
  @spec reset_row(String.t(), term(), map()) :: {:ok, item()} | {:error, error()}
  def reset_row(prefix, kind, %{user_id: _} = actor) do
    with :ok <- check_kind(kind) do
      transact(prefix, fn ->
        before = effective(prefix, kind)

        case Repo.get_by(Row, [kind: kind], prefix: prefix) do
          nil ->
            before

          row ->
            Repo.delete!(row, prefix: prefix)
            after_item = effective(prefix, kind)
            audit!(prefix, row.id, kind, before, after_item, actor)
            after_item
        end
      end)
    end
  end

  @doc "The code of a kind (`nil` = no code, `\"hours\"` = the hours)."
  @spec code_for(String.t(), String.t()) :: String.t() | nil
  def code_for(prefix, kind), do: Enum.find_value(table(prefix), &(&1.kind == kind && &1.code))

  @doc "The legend lines of the given kinds that have a code, in table order."
  @spec legend_for(String.t(), [String.t()]) :: [
          %{kind: String.t(), code: String.t(), legend: String.t() | nil}
        ]
  def legend_for(prefix, kinds) do
    for i <- table(prefix), i.kind in kinds, i.code != nil do
      %{kind: i.kind, code: i.code, legend: i.legend}
    end
  end

  @doc "The given kinds that have no code."
  @spec missing(String.t(), [String.t()]) :: [String.t()]
  def missing(prefix, kinds),
    do: for(i <- table(prefix), i.kind in kinds, i.code == nil, do: i.kind)

  @doc "A plain map of the whole table (string keys) to be stored with a closed month."
  @spec snapshot(String.t()) :: %{String.t() => map()}
  def snapshot(prefix) do
    Map.new(table(prefix), fn i ->
      {i.kind,
       %{
         "code" => i.code,
         "legend" => i.legend,
         "counts_as_worked" => i.counts_as_worked,
         "in_totals" => i.in_totals
       }}
    end)
  end

  # --- write ---

  defp do_put(prefix, kind, body, actor) do
    old = effective(prefix, kind)

    with {:ok, new} <- merge(old, body),
         :ok <- check_row(new),
         :ok <- check_taken(prefix, kind, new) do
      if Map.take(new, @fields) == Map.take(old, @fields) do
        old
      else
        row = upsert!(prefix, kind, new, actor)
        result = item(row)
        audit!(prefix, row.id, kind, old, result, actor)
        result
      end
    else
      {:error, reason} -> Repo.rollback(reason)
    end
  end

  defp merge(old, body) do
    Enum.reduce_while(@fields, {:ok, old}, fn f, {:ok, acc} ->
      case Map.fetch(body, Atom.to_string(f)) do
        :error -> {:cont, {:ok, acc}}
        {:ok, v} -> cast(f, v, acc)
      end
    end)
  end

  defp cast(:code, v, acc) when is_binary(v) and byte_size(v) <= 64 do
    t = String.trim(v)
    t = if String.downcase(t) == @hours, do: @hours, else: t
    {:cont, {:ok, %{acc | code: if(t == "", do: nil, else: t)}}}
  end

  defp cast(:code, nil, acc), do: {:cont, {:ok, %{acc | code: nil}}}
  defp cast(:code, _, _), do: {:halt, {:error, {:time_code_invalid, "code"}}}

  defp cast(:legend, v, acc) when is_binary(v) do
    # Byte bound first (SF-01): the char count is only taken on a value that cannot be huge.
    cond do
      byte_size(v) > @legend_max * 4 or String.length(v) > @legend_max ->
        {:halt, {:error, {:time_legend_too_long, "legend"}}}

      # A NUL byte cannot be stored (INV-8, T-5451).
      String.contains?(v, <<0>>) ->
        {:halt, {:error, {:time_code_invalid, "legend"}}}

      true ->
        {:cont, {:ok, %{acc | legend: if(String.trim(v) == "", do: nil, else: v)}}}
    end
  end

  defp cast(:legend, nil, acc), do: {:cont, {:ok, %{acc | legend: nil}}}
  defp cast(:legend, _, _), do: {:halt, {:error, {:time_code_invalid, "legend"}}}
  defp cast(f, v, acc) when is_boolean(v), do: {:cont, {:ok, Map.put(acc, f, v)}}
  defp cast(f, _, _), do: {:halt, {:error, {:time_code_invalid, Atom.to_string(f)}}}

  defp check_row(%{code: nil, in_totals: true}),
    do: {:error, {:time_code_required_for_totals, "in_totals"}}

  defp check_row(%{code: nil}), do: :ok

  defp check_row(%{code: code, counts_as_worked: worked}) do
    cond do
      String.downcase(code) == @hours ->
        if worked, do: :ok, else: {:error, {:time_code_invalid, "code"}}

      Regex.match?(~r/\A\p{Nd}+\z/u, code) ->
        {:error, {:time_code_invalid, "code"}}

      Regex.match?(~r/\A[\p{L}\p{N}]{1,4}\z/u, code) ->
        :ok

      true ->
        {:error, {:time_code_invalid, "code"}}
    end
  end

  defp check_taken(_prefix, _kind, %{code: nil}), do: :ok

  defp check_taken(prefix, kind, %{code: code}) do
    c = String.downcase(code)

    other =
      if c == @hours,
        do: nil,
        else:
          Enum.find(
            table(prefix),
            &((&1.kind != kind and &1.code) && String.downcase(&1.code) == c)
          )

    if other, do: {:error, {:time_code_taken, "code"}} |> taken(other.kind), else: :ok
  end

  defp taken({:error, {reason, field}}, other_kind), do: {:error, {reason, field, other_kind}}

  defp upsert!(prefix, kind, new, actor) do
    attrs = Map.take(new, @fields) |> Map.put(:changed_by, actor.user_id)

    case Repo.get_by(Row, [kind: kind], prefix: prefix) do
      nil ->
        {:ok, tenant_id} = TenantProvisioning.tenant_id_for_schema_name(prefix)

        Repo.insert!(struct(Row, Map.merge(attrs, %{tenant_id: tenant_id, kind: kind})),
          prefix: prefix
        )

      row ->
        row |> Ecto.Changeset.change(attrs) |> Repo.update!(prefix: prefix)
    end
  end

  defp audit!(prefix, row_id, kind, old, new, actor) do
    {:ok, _} =
      Multi.new()
      |> Audit.append_multi(
        :audit,
        %{
          actor_id: actor.user_id,
          action: "time_code.changed",
          resource_type: "time_code",
          resource_id: row_id,
          before_state: Map.put(Map.take(old, @fields), :kind, kind),
          after_state: Map.put(Map.take(new, @fields), :kind, kind),
          trace_id: Map.get(actor, :trace_id)
        },
        prefix
      )
      |> Repo.transaction()

    :ok
  end

  # One writer at a time per tenant: the code-taken check reads the whole table.
  defp transact(prefix, fun) do
    Repo.transaction(fn ->
      Repo.query!("SELECT pg_advisory_xact_lock(hashtext($1))", ["time_codes:" <> prefix])
      fun.()
    end)
    |> case do
      {:ok, item} -> {:ok, item}
      {:error, {_reason, _field} = e} -> {:error, e}
      {:error, {_reason, _field, _other} = e} -> {:error, e}
    end
  end

  defp check_kind(kind),
    do: if(Kinds.valid?(kind), do: :ok, else: {:error, {:time_kind_unknown, "kind"}})

  defp effective(prefix, kind) do
    case Repo.one(from(r in Row, where: r.kind == ^kind), prefix: prefix) do
      nil ->
        Map.merge(Map.fetch!(Kinds.defaults(country(prefix)), kind), %{
          kind: kind,
          source: :default
        })

      row ->
        item(row)
    end
  end

  defp item(%Row{} = r) do
    %{
      kind: r.kind,
      code: r.code,
      legend: r.legend,
      counts_as_worked: r.counts_as_worked,
      in_totals: r.in_totals,
      source: :tenant
    }
  end

  defp country(prefix) do
    with {:ok, tenant_id} <- TenantProvisioning.tenant_id_for_schema_name(prefix),
         {:ok, tenant} <- Identity.get_tenant(tenant_id) do
      CountryPack.country_of(tenant.settings)
    else
      _ -> CountryPack.default_country()
    end
  end
end

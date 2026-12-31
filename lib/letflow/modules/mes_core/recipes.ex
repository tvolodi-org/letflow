defmodule Letflow.Modules.MesCore.Recipes do
  @moduledoc """
  Write path of the recipe entities of `mes_core` (MES M2, plan `docs/design/mes/13-phase1-plan.md`).

  Practice followed: ISA-95 / ISO 22400 style master recipe with versions, and the GMP rule that an
  approved master record is immutable (ISO 9001 controlled records): a change is a new version. Customisation
  points: the item and unit masters (`catalog_items`), the recipe code, the tolerance per line.

  * `create_recipe/3`: one recipe per product (`uq_mes_recipe_product`); the product is an active catalog item.
  * `create_version/3`: the next draft version number of a recipe (the numbers start at 1).
  * `add_line/3`: an ingredient line on a DRAFT version; the item is an active catalog item and the unit is
    its base unit. `quantity` is a decimal text above 0, `tolerance_pct` a decimal text 0..100.
  * `approve_version/3`: freezes a draft version that has at least one line (`status` approved, approver and
    time stored) and marks the previously approved version of the recipe `superseded`. A frozen
    version refuses every later `add_line` with `:version_frozen`.

  Every call is one transaction under a tenant advisory lock for recipes and writes through
  `Letflow.Entities.Records` with the module authority, then one audit entry. `prefix` comes from the
  authenticated tenant on the server side. `opts` (a map): `:actor_id` (uuid) and `:idempotency_key`
  (text); a missing one raises `ArgumentError`.

  ## The replay of a claimed key (REQ-926 AC7)

  A retry of a write that is already stored answers the STORED RESULT of the first call: the same
  record, the same status, no second row and no second audit entry. A different request under the
  same key stays refused with `:idempotency_key_reuse` (nothing is written), and so does the replay
  of a key of another actor, of another route or of another company (the key lives in the tenant
  schema, so another company's key is not claimed at all).

  The writers own that rule, because Records cannot own it here: Records detects a replay by
  failing its own multi, which a surrounding transaction cannot survive, and the writers mint values
  of their own (the version number, the line number, the approval time), so Records' own request
  compare cannot tell a retry from a different request. Under the lock, a claimed key therefore skips
  the domain checks and the write: the writer reads the event the key claimed, compares the request
  with the document that event wrote, and answers the stored record (or refuses the key). The values
  the server mints are not part of the request and are not compared; the client-supplied ones are
  compared as the writer stores them (a trimmed text, a canonical uuid, a normalised decimal).

  The record that answers is read again, so a record that changed since (a version a later approval
  superseded) reads its current state.
  """

  import Ecto.Query, only: [from: 2, join: 5, select: 3, where: 3]

  alias Letflow.Audit
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Entities.Records
  alias Letflow.EventStore.Event
  alias Letflow.EventStore.IdempotencyRecord
  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.ReadApi
  alias Letflow.Repo

  @recipe "mes_recipe"
  @version "mes_recipe_version"
  @line "mes_recipe_line"
  @max_text 200

  # The event types of the record writes (Records appends one of them per write).
  @created "ENTITY_RECORD_CREATED"
  @updated "ENTITY_RECORD_UPDATED"

  @spec create_recipe(String.t(), map(), map()) :: {:ok, map()} | {:error, term()}
  def create_recipe(prefix, attrs, opts) when is_binary(prefix) and is_map(attrs) do
    request = %{
      type: @recipe,
      event: @created,
      id: nil,
      fields: %{
        "code" => text_of(attrs["code"]),
        "name" => text_of(attrs["name"]),
        "product_item_id" => uuid_of(attrs["product_item_id"])
      }
    }

    run_recipe(prefix, opts, "create_recipe/3", request, fn actor, idem ->
      with {:ok, code} <- text(attrs["code"], :code_invalid),
           {:ok, name} <- text(attrs["name"], :name_invalid),
           {:ok, product} <- active_item(prefix, attrs["product_item_id"], :product_not_found),
           :ok <- unique(prefix, @recipe, "product_item_id", product, :recipe_exists),
           :ok <- unique(prefix, @recipe, "code", code, :code_taken) do
        fv = %{"code" => code, "name" => name, "product_item_id" => product, "active" => true}
        write(prefix, :create, @recipe, nil, fv, actor, idem, "mes_recipe.created")
      end
    end)
  end

  @spec create_version(String.t(), term(), map()) :: {:ok, map()} | {:error, term()}
  def create_version(prefix, recipe_id, opts) when is_binary(prefix) do
    request = %{
      type: @version,
      event: @created,
      id: nil,
      fields: %{"recipe_id" => uuid_of(recipe_id)}
    }

    run_recipe(prefix, opts, "create_version/3", request, fn actor, idem ->
      with {:ok, rid} <- fetch(prefix, recipe_id, @recipe, :recipe_not_found) do
        next = max_of(prefix, @version, "recipe_id", rid, "version_no") + 1
        fv = %{"recipe_id" => rid, "version_no" => next, "status" => "draft"}
        write(prefix, :create, @version, nil, fv, actor, idem, "mes_recipe_version.created")
      end
    end)
  end

  @spec add_line(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def add_line(prefix, version_id, attrs, opts) when is_binary(prefix) and is_map(attrs) do
    request = %{
      type: @line,
      event: @created,
      id: nil,
      fields: %{
        "version_id" => uuid_of(version_id),
        "item_id" => uuid_of(attrs["item_id"]),
        "uom_id" => uuid_of(attrs["uom_id"]),
        "quantity" => decimal_of(attrs["quantity"], :gt),
        "tolerance_pct" => decimal_of(attrs["tolerance_pct"] || "0", :range)
      }
    }

    run_recipe(prefix, opts, "add_line/4", request, fn actor, idem ->
      with {:ok, vid} <- fetch(prefix, version_id, @version, :version_not_found),
           :ok <- draft?(prefix, vid),
           {:ok, item} <- active_item(prefix, attrs["item_id"], :item_not_found),
           true <-
             CatalogItems.item_uom_valid?(prefix, item, attrs["uom_id"]) || {:error, :uom_invalid},
           {:ok, qty} <- decimal(attrs["quantity"], :quantity_invalid, :gt),
           {:ok, tol} <- decimal(attrs["tolerance_pct"] || "0", :tolerance_invalid, :range) do
        fv = %{
          "version_id" => vid,
          "line_no" => max_of(prefix, @line, "version_id", vid, "line_no") + 1,
          "item_id" => item,
          "uom_id" => String.downcase(attrs["uom_id"]),
          "quantity" => qty,
          "tolerance_pct" => tol
        }

        write(prefix, :create, @line, nil, fv, actor, idem, "mes_recipe_line.created")
      end
    end)
  end

  @spec approve_version(String.t(), term(), map()) :: {:ok, map()} | {:error, term()}
  def approve_version(prefix, version_id, opts) when is_binary(prefix) do
    # the approve writes the version itself, so the request is the version of the path
    request = %{type: @version, event: @updated, id: uuid_of(version_id), fields: %{}}

    run_recipe(prefix, opts, "approve_version/3", request, fn actor, idem ->
      with {:ok, vid} <- fetch(prefix, version_id, @version, :version_not_found),
           :ok <- draft?(prefix, vid),
           :ok <- has_line?(prefix, vid),
           {:ok, fv} <- fields(prefix, vid),
           :ok <- supersede_approved(prefix, fv["recipe_id"], actor, idem) do
        new =
          Map.merge(fv, %{
            "status" => "approved",
            "approved_by" => actor,
            "approved_at" => DateTime.to_iso8601(DateTime.utc_now())
          })

        write(prefix, :update, @version, vid, new, actor, idem, "mes_recipe_version.approved")
      end
    end)
  end

  # --- internals -------------------------------------------------------------------------------

  @doc false
  def run(prefix, opts, fname, fun) do
    {actor, idem} = opts!(opts, fname)

    in_transaction(prefix, fn -> fun.(actor, idem) end)
  end

  # The recipe writers (REQ-926 AC7): a claimed key answers the stored result of the first call
  # instead of writing again. A key that is not claimed takes the ordinary path (the domain checks
  # and the write).
  @doc false
  def run_recipe(prefix, opts, fname, request, fun) do
    {actor, idem} = opts!(opts, fname)

    in_transaction(prefix, fn ->
      # The claim is read under the lock the write takes, so a request that waits for the first
      # one sees the claimed key and answers its stored result instead of writing again.
      if replay?(prefix, idem) do
        replay(prefix, idem, actor, request)
      else
        fun.(actor, idem)
      end
    end)
  end

  defp opts!(opts, fname) do
    actor = opt!(opts, :actor_id, fname)
    idem = opt!(opts, :idempotency_key, fname)

    unless match?({:ok, _}, Ecto.UUID.cast(actor)) and is_binary(idem),
      do: raise(ArgumentError, "#{fname} opts :actor_id must be a uuid and :idempotency_key text")

    {actor, idem}
  end

  defp in_transaction(prefix, fun) do
    Repo.transaction(fn ->
      Repo.query!("SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", [
        prefix <> ":mes_recipes"
      ])

      case fun.() do
        {:ok, result} -> result
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  # -- the replay of a claimed key (REQ-926 AC7) --------------------------------------------------

  # The key is claimed when the event store holds a row for it (the same check the other modules
  # of the platform use).
  defp replay?(prefix, idem) do
    Repo.exists?(from(i in IdempotencyRecord, where: i.idempotency_key == ^idem), prefix: prefix)
  end

  # The event the key claimed: the write of the first call, with the document it wrote.
  defp claimed(prefix, idem) do
    IdempotencyRecord
    |> join(:inner, [i], e in Event,
      on: e.event_id == i.event_id and e.created_at == i.event_created_at
    )
    |> where([i, _e], i.idempotency_key == ^idem)
    |> select([_i, e], struct(e, [:event_id, :event_type, :actor_id, :payload]))
    |> Repo.one(prefix: prefix)
  end

  # The answer of a claimed key: the stored record of the first call, or the plain refusal of a key
  # that is not this request's. Nothing is written and no audit entry is made.
  defp replay(prefix, idem, actor, request) do
    with %Event{} = event <- claimed(prefix, idem),
         :ok <- same_actor?(event, actor),
         :ok <- same_write?(event, request),
         {:ok, record} <- ReadApi.lookup(prefix, record_id(event), [request.type]) do
      {:ok, record}
    else
      _other -> {:error, :idempotency_key_reuse}
    end
  end

  # The key belongs to the actor who claimed it: another principal's replay is a refusal, never the
  # stored record.
  defp same_actor?(%Event{actor_id: id}, actor) do
    if match?({:ok, ^actor}, Ecto.UUID.cast(id)),
      do: :ok,
      else: {:error, :idempotency_key_reuse}
  end

  # The first call wrote the same thing: the same write (a create or an update), of the same entity
  # type, of the same target record (an update binds its record) and with the same client-supplied
  # values. The values the server mints (the version number, the line number, the approval time) are
  # not part of the request and are not compared.
  defp same_write?(%Event{event_type: type, payload: payload}, request) do
    fields = Map.get(payload, "field_values")

    if type == request.event and Map.get(payload, "entity_type") == request.type and
         (is_nil(request.id) or Map.get(payload, "record_id") == request.id) and is_map(fields) and
         Enum.all?(request.fields, fn {key, value} -> Map.get(fields, key) == value end) do
      :ok
    else
      {:error, :idempotency_key_reuse}
    end
  end

  defp record_id(%Event{payload: payload}), do: Map.get(payload, "record_id")

  # The client-supplied value as the writer stores it, for the compare above. A value the writer
  # refuses is left as it came: the write chain refuses it in its own order, and the compare finds
  # no stored value equal to it.
  defp text_of(value) do
    case text(value, :text_invalid) do
      {:ok, trimmed} -> trimmed
      _other -> value
    end
  end

  defp uuid_of(value) do
    case Ecto.UUID.cast(value) do
      {:ok, uuid} -> uuid
      _other -> value
    end
  end

  defp decimal_of(value, mode) do
    case decimal(value, :decimal_invalid, mode) do
      {:ok, decimal} -> decimal
      _other -> value
    end
  end

  defp opt!(opts, key, fname) when is_map(opts) do
    case Map.get(opts, key) do
      v when is_binary(v) -> v
      _ -> raise ArgumentError, "#{fname} opts needs #{inspect(key)}"
    end
  end

  defp draft?(prefix, vid) do
    case fields(prefix, vid) do
      {:ok, %{"status" => "draft"}} -> :ok
      _ -> {:error, :version_frozen}
    end
  end

  defp has_line?(prefix, vid) do
    if max_of(prefix, @line, "version_id", vid, "line_no") > 0, do: :ok, else: {:error, :no_lines}
  end

  # A refusal of any superseding write (Records or audit) stops the approval: the caller's transaction
  # rolls back, so no version changes state on a refused approval.
  defp supersede_approved(prefix, recipe_id, actor, idem) do
    prefix
    |> rows(@version, "recipe_id", recipe_id)
    |> Enum.filter(fn {_id, fv} -> fv["status"] == "approved" end)
    |> Enum.reduce_while(:ok, fn {id, fv}, :ok ->
      case write(
             prefix,
             :update,
             @version,
             id,
             Map.put(fv, "status", "superseded"),
             actor,
             idem <> ":sup",
             "mes_recipe_version.superseded"
           ) do
        {:ok, _} -> {:cont, :ok}
        {:error, _reason} = refusal -> {:halt, refusal}
      end
    end)
  end

  @doc false
  def rows(prefix, type, key, value) do
    from(r in Latest,
      where:
        r.entity_type == ^type and not r.deleted and
          fragment("?->>? = ?", r.field_values, ^key, ^value),
      select: {r.record_id, r.field_values}
    )
    |> Repo.all(prefix: prefix)
  end

  @doc false
  def all(prefix, type) do
    from(r in Latest,
      where: r.entity_type == ^type and not r.deleted,
      select: {r.record_id, r.field_values}
    )
    |> Repo.all(prefix: prefix)
  end

  @doc false
  def max_of(prefix, type, key, value, num) do
    prefix
    |> rows(type, key, value)
    |> Enum.map(fn {_, fv} -> fv[num] end)
    |> Enum.max(fn -> 0 end)
  end

  defp unique(prefix, type, key, value, reason),
    do: if(rows(prefix, type, key, value) == [], do: :ok, else: {:error, reason})

  defp fields(prefix, id) do
    case ReadApi.lookup(prefix, id, [@recipe, @version, @line]) do
      {:ok, m} -> {:ok, Map.drop(m, ["record_id", "entity_type"])}
      _ -> {:error, :version_not_found}
    end
  end

  @doc false
  def fetch(prefix, id, type, reason) do
    with true <- is_binary(id),
         {:ok, uuid} <- Ecto.UUID.cast(id),
         {:ok, %{"entity_type" => ^type}} <- ReadApi.lookup(prefix, uuid, [type]) do
      {:ok, uuid}
    else
      _ -> {:error, reason}
    end
  end

  @doc false
  def active_item(prefix, id, reason) do
    case is_binary(id) && CatalogItems.lookup(prefix, id) do
      {:ok, %{"entity_type" => "catalog_item", "active" => true, "record_id" => rid}} ->
        {:ok, rid}

      _ ->
        {:error, reason}
    end
  end

  defp text(v, reason) when is_binary(v) and byte_size(v) <= @max_text do
    if String.valid?(v) and String.trim(v) != "",
      do: {:ok, String.trim(v)},
      else: {:error, reason}
  end

  defp text(_, reason), do: {:error, reason}

  # Decimal text bounded in bytes before parsing (SF-01): `:gt` means above 0 and below 1e9, `:range` 0..100; at most 6 decimals, so the stored text is short.
  @doc false
  def decimal(v, reason, mode) when is_binary(v) and byte_size(v) <= 20 do
    case Decimal.parse(v) do
      {d, ""} ->
        ok? =
          not (Decimal.inf?(d) or Decimal.nan?(d)) and d.exp >= -6 and
            if(mode == :gt,
              do: Decimal.gt?(d, 0) and Decimal.lt?(d, 1_000_000_000),
              else: Decimal.compare(d, 0) != :lt and Decimal.compare(d, 100) != :gt
            )

        if ok?, do: {:ok, Decimal.to_string(d, :normal)}, else: {:error, reason}

      _ ->
        {:error, reason}
    end
  end

  def decimal(_, reason, _), do: {:error, reason}

  @doc false
  def write(prefix, kind, type, id, fv, actor, idem, action) do
    attrs = %{entity_type: type, field_values: fv, actor_id: actor, idempotency_key: idem}
    owner = ManagedTypes.owner_for!(Letflow.Modules.MesCore)

    result =
      case kind do
        # scope-all: SEC-518-R1 (mes_core module, recipe types tenant-wide; own-record system path)
        :create -> Records.create_record(attrs, prefix, owner)
        # scope-all: SEC-518-R1 (mes_core module, recipe types tenant-wide; own-record system path)
        :update -> Records.update_record(Map.put(attrs, :record_id, id), prefix, owner)
      end

    with {:ok, %{record: record}} <- result,
         :ok <- audit(prefix, actor, action, record.record_id, fv) do
      ReadApi.lookup(prefix, record.record_id, [type])
    end
  end

  # INV-8: Audit raises on a database failure; the rescue turns the raise into a refusal.
  defp audit(prefix, actor, action, id, fv) do
    entry = %{
      actor_id: actor,
      action: action,
      resource_type: action |> String.split(".") |> hd(),
      resource_id: id,
      before_state: nil,
      after_state: fv
    }

    case Audit.insert_entry(Repo, entry, prefix) do
      {:ok, _} -> :ok
      {:error, _} -> {:error, :audit_failed}
    end
  rescue
    _ -> {:error, :audit_failed}
  end
end

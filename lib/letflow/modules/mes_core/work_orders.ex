defmodule Letflow.Modules.MesCore.WorkOrders do
  @moduledoc """
  Write path of the work order and batch record entities of `mes_core` (MES M3, plan
  `docs/design/mes/13-phase1-plan.md`).

  Practice followed: ISA-95 / IEC 62264 production order (a work order plans one run of a master recipe)
  and ISA-88 batch record (what was produced, kept once and never changed; ISO 9001 clause 7.5 controlled
  records). Customisation points: the number prefix (`opts[:number_prefix]`, default `WO`, letters and
  digits, at most 8 bytes), the recipe versions and the item units of the tenant's masters.

  * `create_work_order/3`: a draft order of an APPROVED recipe version. The number is
    `<prefix>-<year>-<6 digits>`, the sequence restarts every calendar year (of the
    tenant zone) and is taken under the recipe advisory lock, so two orders never share a number. The product is the recipe's product; the unit
    must be its base unit; `quantity` is decimal text above 0.
  * `transition/4`: the status flow `draft -> released -> in_progress -> completed`; `cancelled` from
    `draft`, `released` or `in_progress`. `completed` needs at least one batch record. Any other step
    answers `:transition_refused`; an unknown target answers `:status_invalid`.
  * `record_batch/4`: one batch record on an `in_progress` order: next `batch_no` from 1, `lot_code` text,
    `quantity` decimal text above 0, recorder and time stored. Records are never updated.

  Every call is one transaction under the recipes advisory lock; the writes and the audit entry go through
  `Letflow.Modules.MesCore.Recipes` (same module authority, same `opts`: `:actor_id` uuid and
  `:idempotency_key` text). `prefix` comes from the authenticated tenant on the server side. The routes
  are `Letflow.Modules.MesCore.Router` (REQ-927).
  """

  alias Letflow.Identity.TenantTimezone
  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.MesCore.Recipes
  alias Letflow.Modules.ReadApi
  alias Letflow.TenantProvisioning

  @order "mes_work_order"
  @batch "mes_batch_record"
  @version "mes_recipe_version"
  @recipe "mes_recipe"

  @flow %{
    "draft" => ["released", "cancelled"],
    "released" => ["in_progress", "cancelled"],
    "in_progress" => ["completed", "cancelled"],
    "completed" => [],
    "cancelled" => []
  }

  @spec create_work_order(String.t(), map(), map()) :: {:ok, map()} | {:error, term()}
  def create_work_order(prefix, attrs, opts) when is_binary(prefix) and is_map(attrs) do
    Recipes.run(prefix, opts, "create_work_order/3", fn actor, idem ->
      with {:ok, vid} <-
             Recipes.fetch(prefix, attrs["recipe_version_id"], @version, :version_not_found),
           {:ok, %{"status" => "approved", "recipe_id" => rid}} <- get(prefix, vid, @version),
           {:ok, %{"product_item_id" => product}} <- get(prefix, rid, @recipe),
           true <-
             CatalogItems.item_uom_valid?(prefix, product, attrs["uom_id"]) ||
               {:error, :uom_invalid},
           {:ok, qty} <- Recipes.decimal(attrs["quantity"], :quantity_invalid, :gt),
           {:ok, pfx} <- number_prefix(opts) do
        year = number_year(prefix, opts)
        seq = Recipes.max_of(prefix, @order, "number_year", year, "number_seq") + 1

        fv = %{
          "number" => "#{pfx}-#{year}-#{String.pad_leading(Integer.to_string(seq), 6, "0")}",
          "number_year" => year,
          "number_seq" => seq,
          "recipe_version_id" => vid,
          "product_item_id" => product,
          "uom_id" => String.downcase(attrs["uom_id"]),
          "quantity" => qty,
          "status" => "draft"
        }

        Recipes.write(prefix, :create, @order, nil, fv, actor, idem, "mes_work_order.created")
      else
        {:ok, %{}} -> {:error, :version_not_approved}
        other -> other
      end
    end)
  end

  # The year of the number is the year on the tenant's wall clock, as for every other year series:
  # the UTC year is the old one during the first hours of 1 January (T-5571). `opts.now` is the
  # test clock.
  defp number_year(prefix, opts) do
    now = Map.get_lazy(opts, :now, &DateTime.utc_now/0)

    zone =
      case TenantProvisioning.tenant_id_for_schema_name(prefix) do
        {:ok, tenant_id} -> TenantTimezone.of_tenant_id(tenant_id)
        _ -> TenantTimezone.default()
      end

    case TenantTimezone.year_at(now, zone) do
      {:ok, year} -> Integer.to_string(year)
      _ -> Integer.to_string(TenantTimezone.fallback_year(now))
    end
  end

  @spec transition(String.t(), term(), term(), map()) :: {:ok, map()} | {:error, term()}
  def transition(prefix, order_id, to, opts) when is_binary(prefix) do
    Recipes.run(prefix, opts, "transition/4", fn actor, idem ->
      with {:ok, oid} <- Recipes.fetch(prefix, order_id, @order, :order_not_found),
           :ok <- known(to),
           {:ok, fv} <- get(prefix, oid, @order),
           :ok <- allowed(fv["status"], to),
           :ok <- batch_needed(prefix, oid, to) do
        Recipes.write(
          prefix,
          :update,
          @order,
          oid,
          Map.put(fv, "status", to),
          actor,
          idem,
          "mes_work_order.#{to}"
        )
      end
    end)
  end

  @spec record_batch(String.t(), term(), map(), map()) :: {:ok, map()} | {:error, term()}
  def record_batch(prefix, order_id, attrs, opts) when is_binary(prefix) and is_map(attrs) do
    Recipes.run(prefix, opts, "record_batch/4", fn actor, idem ->
      with {:ok, oid} <- Recipes.fetch(prefix, order_id, @order, :order_not_found),
           {:ok, %{"status" => "in_progress"}} <- get(prefix, oid, @order),
           {:ok, lot} <- lot(attrs["lot_code"]),
           {:ok, qty} <- Recipes.decimal(attrs["quantity"], :quantity_invalid, :gt) do
        fv = %{
          "work_order_id" => oid,
          "batch_no" => Recipes.max_of(prefix, @batch, "work_order_id", oid, "batch_no") + 1,
          "lot_code" => lot,
          "quantity" => qty,
          "recorded_by" => actor,
          "recorded_at" => DateTime.to_iso8601(DateTime.utc_now())
        }

        Recipes.write(prefix, :create, @batch, nil, fv, actor, idem, "mes_batch_record.recorded")
      else
        {:ok, %{}} -> {:error, :order_not_in_progress}
        other -> other
      end
    end)
  end

  defp get(prefix, id, type) do
    case ReadApi.lookup(prefix, id, [type]) do
      {:ok, m} -> {:ok, Map.drop(m, ["record_id", "entity_type"])}
      _ -> {:error, :not_found}
    end
  end

  defp known(to) when is_binary(to) and is_map_key(@flow, to), do: :ok
  defp known(_), do: {:error, :status_invalid}

  defp allowed(from, to),
    do: if(to in Map.get(@flow, from, []), do: :ok, else: {:error, :transition_refused})

  defp batch_needed(prefix, oid, "completed"),
    do:
      if(Recipes.max_of(prefix, @batch, "work_order_id", oid, "batch_no") > 0,
        do: :ok,
        else: {:error, :no_batches}
      )

  defp batch_needed(_, _, _), do: :ok

  defp number_prefix(opts) do
    case Map.get(opts, :number_prefix, "WO") do
      p when is_binary(p) and byte_size(p) in 1..8 ->
        if p =~ ~r/\A[A-Za-z0-9]+\z/, do: {:ok, p}, else: {:error, :number_prefix_invalid}

      _ ->
        {:error, :number_prefix_invalid}
    end
  end

  defp lot(v) when is_binary(v) and byte_size(v) <= 50 do
    if String.valid?(v) and String.trim(v) != "",
      do: {:ok, String.trim(v)},
      else: {:error, :lot_invalid}
  end

  defp lot(_), do: {:error, :lot_invalid}
end

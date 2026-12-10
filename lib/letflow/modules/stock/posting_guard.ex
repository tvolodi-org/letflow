defmodule Letflow.Modules.Stock.PostingGuard do
  @moduledoc """
  MES-S2 (T-4250, BP-MES-10, D-269): the composed posting guard of the `stock` ledger registration
  (`posting_guard: {Letflow.Modules.Stock.PostingGuard, :check}`). The registration has one guard
  slot, so this module composes two rules, in this order:

  1. the count freeze (`Letflow.Modules.Stock.FreezeGuard.check/2`, unchanged). A freeze refusal is
     returned as it is (`{:held, number}`, wire code `location_frozen` by the registration alias)
     and the lot rule is not read.
  2. the lot rule, only when the stock setting `lot_hold_enabled` is `true` (absent means false):
     a lot whose `quality_status` is `quarantine` or `rejected` cannot leave stock. The held causes
     are the module attribute `@held_causes` (`issue`, `hand_over`, `kind_change_out`,
     `batch_consume`), and a `transfer` whose to-side (`in_keys` of the summary, the legs with a
     positive quantity) is a customer location (`customer_location` is JSON `true`). Everything
     else is allowed: receipt, opening, write_off (a rejected lot can be scrapped), return, counts,
     batch_produce, reversals, transfers between own places and from a customer place.

  A lot with no stored status counts as released (`Letflow.Modules.CatalogItems.Lots` stores no
  field for a released lot). A lot row with any other status text raises: the platform fails closed
  (`ledger_guard_failed`). The refusal is `{:held, "lot-quarantine" | "lot-rejected", :unaliased}`:
  the platform answers the core code `posting_held` (409) without the registration alias, and writes
  its own `ledger.posting_held` audit entry.

  The reads are by tenant `prefix` only, with typed binds, and the guard writes nothing and takes
  no lock of its own (it runs under the shared hold of the ledger; the quality writer takes the
  exclusive hold, so a status change and a posting serialise, decision 0087).
  """

  import Ecto.Query, only: [from: 2]

  alias Letflow.Entities.Record.Latest
  alias Letflow.Modules.Stock.FreezeGuard
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo

  @held_causes ~w(issue hand_over kind_change_out batch_consume)
  @held_statuses ~w(quarantine rejected)

  @doc "The guard of the `stock` registration (arity 2)."
  @spec check(String.t(), map()) :: :ok | {:held, String.t()} | {:held, String.t(), :unaliased}
  def check(prefix, %{ledger_id: "stock"} = summary) when is_binary(prefix) do
    case FreezeGuard.check(prefix, summary) do
      :ok -> lot_rule(prefix, summary)
      held -> held
    end
  end

  def check(_prefix, _summary), do: :ok

  defp lot_rule(prefix, %{cause: cause} = summary)
       when cause in @held_causes or cause == "transfer" do
    if lot_hold_enabled?(prefix) do
      case candidate_keys(prefix, summary) do
        [] -> :ok
        keys -> first_held(prefix, keys)
      end
    else
      :ok
    end
  end

  defp lot_rule(_prefix, _summary), do: :ok

  defp lot_hold_enabled?(prefix) do
    case Repo.get_by(TenantModule, [module_id: "stock", status: :active], prefix: prefix) do
      %TenantModule{settings: %{"lot_hold_enabled" => true}} -> true
      _ -> false
    end
  end

  defp candidate_keys(_prefix, %{cause: cause, keys: keys}) when cause in @held_causes, do: keys

  defp candidate_keys(prefix, %{cause: "transfer", keys: keys} = summary) do
    in_keys = Map.get(summary, :in_keys, [])

    case customer_locations(prefix, in_keys) do
      [] -> []
      customers -> Enum.filter(keys, &(&1["location"] in customers and &1 in in_keys))
    end
  end

  defp customer_locations(_prefix, []), do: []

  defp customer_locations(prefix, in_keys) do
    ids = uuids(Enum.map(in_keys, & &1["location"]))

    if ids == [] do
      []
    else
      from(l in Latest,
        where:
          l.entity_type == "location_node" and l.deleted == false and
            l.record_id in type(^ids, {:array, Ecto.UUID}) and
            fragment("?->>'customer_location' = 'true'", l.field_values),
        select: l.record_id
      )
      |> Repo.all(prefix: prefix)
    end
  end

  defp first_held(prefix, keys) do
    ids = uuids(Enum.map(keys, & &1["lot"]))

    if ids == [] do
      :ok
    else
      statuses =
        from(l in Latest,
          where:
            l.entity_type == "catalog_lot" and l.deleted == false and
              l.record_id in type(^ids, {:array, Ecto.UUID}),
          select: {l.record_id, fragment("?->>'quality_status'", l.field_values)}
        )
        |> Repo.all(prefix: prefix)
        |> Map.new()

      Enum.find_value(keys, :ok, fn key ->
        case Map.get(statuses, normalize(key["lot"])) do
          status when status in @held_statuses -> {:held, "lot-" <> status, :unaliased}
          s when s in [nil, "released"] -> nil
          other -> raise "stock lot hold: unknown quality_status #{inspect(other)}"
        end
      end)
    end
  end

  defp uuids(values) do
    values |> Enum.map(&normalize/1) |> Enum.reject(&is_nil/1) |> Enum.uniq()
  end

  defp normalize(value) when is_binary(value) and value != "" do
    case Ecto.UUID.cast(value) do
      {:ok, uuid} -> uuid
      :error -> nil
    end
  end

  defp normalize(_value), do: nil
end

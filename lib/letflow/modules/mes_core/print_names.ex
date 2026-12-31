defmodule Letflow.Modules.MesCore.PrintNames do
  @moduledoc """
  T-5536: the names the two production papers print beside their data (the certificate of quality and
  the batch report), read with the tenant prefix only (INV-1). The form mappers stay pure: the map this
  module builds goes in beside the certificate or the report map.

    * `items` and `uoms`: record id => `%{code, name}`;
    * `people`: user id => the full name of the employee linked to the user, else the display name of the
      user. An id with neither is absent, and the paper prints the words for an unknown employee;
    * `offsets`: the stored instant => its UTC offset in seconds in the time zone of the company;
    * `company`: the only active legal entity of the company (`name`, `name_kk`, `name_ru`, `bin`), or
      `nil` when there is none or there are several (a production order has no department to choose by).
  """

  alias Letflow.Identity
  alias Letflow.Modules.CatalogItems
  alias Letflow.Modules.Org
  alias Letflow.Modules.ReadApi
  alias Letflow.Modules.Stock.CountPaperworkSource

  @company "org_legal_entity"

  @doc "The names of one certificate (`Certificate.read/2`)."
  @spec certificate(String.t(), Ecto.UUID.t(), map()) :: map()
  def certificate(prefix, tenant_id, cert) when is_binary(prefix) and is_map(cert) do
    batches = list(cert["batches"])
    samples = list(cert["qc_samples"])
    sigs = cert["deviations"] |> list() |> Enum.flat_map(&list(&1["signatures"]))
    release = cert["release"] || %{}

    read(prefix, tenant_id, %{
      items: [get_in(cert, ["lot", "item_id"])],
      uoms: Enum.map(batches, & &1["unit"]),
      people:
        Enum.map(samples, & &1["decided_by"]) ++
          Enum.map(sigs, & &1["signer_id"]) ++ [release["decided_by"]],
      instants:
        Enum.map(batches, & &1["recorded_at"]) ++
          Enum.map(samples, & &1["decided_at"]) ++
          Enum.map(sigs, & &1["signed_at"]) ++ [release["decided_at"]]
    })
    |> Map.put(:company, company(prefix))
  end

  @doc "The names of one batch report (`BatchReport.read/2`)."
  @spec batch_report(String.t(), Ecto.UUID.t(), map()) :: map()
  def batch_report(prefix, tenant_id, report) when is_binary(prefix) and is_map(report) do
    batch = report["batch"] || %{}
    order = report["work_order"] || %{}
    version = report["recipe_version"] || %{}
    samples = list(report["qc_samples"])
    sigs = report["deviations"] |> list() |> Enum.flat_map(&list(&1["signatures"]))

    read(prefix, tenant_id, %{
      items: [order["product_item_id"]],
      uoms: [order["uom_id"]],
      people:
        [batch["recorded_by"], version["approved_by"]] ++
          Enum.map(samples, & &1["decided_by"]) ++ Enum.map(sigs, & &1["signer_id"]),
      instants:
        [batch["recorded_at"], version["approved_at"]] ++
          Enum.map(samples, & &1["decided_at"]) ++ Enum.map(sigs, & &1["signed_at"])
    })
  end

  defp read(prefix, tenant_id, wanted) do
    zone = CountPaperworkSource.zone(tenant_id)

    %{
      items: resolve(wanted.items, &master(prefix, &1)),
      uoms: resolve(wanted.uoms, &master(prefix, &1)),
      people: resolve(wanted.people, &person(prefix, &1)),
      offsets: resolve(wanted.instants, &CountPaperworkSource.offset(zone, &1))
    }
  end

  defp resolve(keys, fun) do
    keys
    |> Enum.filter(&is_binary/1)
    |> Enum.uniq()
    |> Enum.reduce(%{}, fn key, acc ->
      case fun.(key) do
        nil -> acc
        value -> Map.put(acc, key, value)
      end
    end)
  end

  defp master(prefix, id) do
    case CatalogItems.lookup(prefix, id) do
      {:ok, r} -> %{code: r["code"], name: r["name"]}
      _ -> nil
    end
  end

  defp person(prefix, user_id) do
    case Ecto.UUID.cast(user_id) do
      {:ok, uuid} -> employee_name(prefix, uuid) || user_name(prefix, uuid)
      :error -> nil
    end
  end

  defp employee_name(prefix, user_id) do
    case Org.employee_for_user(prefix, user_id) do
      {:ok, employee} -> present(employee["full_name"])
      _ -> nil
    end
  end

  defp user_name(prefix, user_id) do
    case Identity.get_user(user_id, prefix: prefix) do
      {:ok, user} -> present(user.display_name)
      _ -> nil
    end
  end

  defp company(prefix) do
    case ReadApi.list_active(prefix, @company) do
      {:ok, [le]} ->
        %{name: le["name"], name_kk: le["name_kk"], name_ru: le["name_ru"], bin: le["bin"]}

      _ ->
        nil
    end
  end

  defp present(text) when is_binary(text) do
    if String.trim(text) == "", do: nil, else: String.trim(text)
  end

  defp present(_), do: nil

  defp list(l) when is_list(l), do: Enum.filter(l, &is_map/1)
  defp list(_), do: []
end

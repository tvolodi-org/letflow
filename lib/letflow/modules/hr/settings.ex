defmodule Letflow.Modules.Hr.Settings do
  @moduledoc """
  T-4442 (HR slice H7, build task H7-1; design `docs/bp/hr/h7-bonus-director-open-processes.md` D1):
  the module setting `unlinked_kinds`, the order kinds the employee card offers under "New
  document" (documents with no process, created from the card). Start value `["bonus",
  "weekend_work", "overtime", "business_trip", "transfer"]` (REQ-940, SR-17: the kinds the module
  writes by hand, the ones whose start is draft in the registry
  `Letflow.Modules.Hr.OrderKinds`). A kind
  moves from "unlinked" to a process later by configuration, so the list is a setting and not a
  constant of the screen.

  `unlinked_kinds/1` reads the active install row of the tenant (`prefix` from the token only,
  INV-1). An unset, unreadable or invalid value reads as the default; kinds the registry
  (`Letflow.Modules.Hr.OrderKinds`) does not know are dropped, and `cancellation` never is offered
  (it is made by the cancel action). Own file: the entry file is scanned by the H4 purity scan.
  """

  alias Letflow.Identity.TenantSettings
  alias Letflow.Modules.Hr.OrderKinds
  alias Letflow.Modules.TenantModule
  alias Letflow.Repo

  @default ["bonus", "weekend_work", "overtime", "business_trip", "transfer"]

  @doc "The default list: the kinds the module writes by hand (the kinds whose start is draft in the registry)."
  @spec default_unlinked_kinds() :: [String.t()]
  def default_unlinked_kinds, do: @default

  @doc "The unlinked kinds of the tenant, in the stored order, known kinds only."
  @spec unlinked_kinds(String.t()) :: [String.t()]
  def unlinked_kinds(prefix) when is_binary(prefix) do
    # T-4820 (D-277): the tenant setting `hr.unlinked_kinds` first, then the legacy module row.
    case TenantSettings.hr_unlinked_kinds(TenantSettings.of_prefix(prefix)) do
      kinds when is_list(kinds) -> kinds |> Enum.filter(&offered?/1) |> Enum.uniq()
      nil -> legacy_unlinked_kinds(prefix)
    end
  end

  defp legacy_unlinked_kinds(prefix) do
    case Repo.get_by(TenantModule, [module_id: "hr", status: :active], prefix: prefix) do
      %TenantModule{settings: %{"unlinked_kinds" => kinds}} when is_list(kinds) ->
        kinds |> Enum.filter(&offered?/1) |> Enum.uniq()

      _ ->
        @default
    end
  rescue
    _ -> @default
  end

  @doc """
  Stores the list, keeping every other settings key (`role_grants`, the per-role grants of the
  module, live in the same map). Only
  known, offerable kinds are accepted (`{:error, :invalid_kinds}`); `{:error, :not_installed}`
  when the module has no active row.
  """
  @spec put_unlinked_kinds(String.t(), term()) :: {:ok, [String.t()]} | {:error, term()}
  def put_unlinked_kinds(prefix, kinds) when is_binary(prefix) do
    with true <- is_list(kinds) and Enum.all?(kinds, &(is_binary(&1) and offered?(&1))),
         %TenantModule{} = row <-
           Repo.get_by(TenantModule, [module_id: "hr", status: :active], prefix: prefix) do
      kinds = Enum.uniq(kinds)

      row
      |> TenantModule.settings_changeset(%{
        settings: Map.put(row.settings || %{}, "unlinked_kinds", kinds)
      })
      |> Repo.update(prefix: prefix)
      |> case do
        {:ok, _} -> {:ok, kinds}
        {:error, _} = err -> err
      end
    else
      false -> {:error, :invalid_kinds}
      nil -> {:error, :not_installed}
    end
  end

  # -- the timesheet settings (T-4412, design h6-timesheet.md section 1, D4) ----------------------

  @hours_per_day_default "8"
  @rounding_steps ~w(0.01 0.25 0.5 1)
  @rounding_default "0.01"

  @doc "The rounding steps a tenant may choose."
  @spec rounding_steps() :: [String.t()]
  def rounding_steps, do: @rounding_steps

  @doc "`timesheet.hours_per_day` as a Decimal (default 8); an unset or invalid value reads as the default."
  @spec hours_per_day(String.t()) :: Decimal.t()
  def hours_per_day(prefix) when is_binary(prefix) do
    case parse_hours(stored(prefix, "timesheet.hours_per_day")) do
      {:ok, d} -> d
      :error -> Decimal.new(@hours_per_day_default)
    end
  end

  @doc "`timesheet.hours_rounding` as a Decimal step (default 0.01); an invalid value reads as the default."
  @spec hours_rounding(String.t()) :: Decimal.t()
  def hours_rounding(prefix) when is_binary(prefix) do
    case stored(prefix, "timesheet.hours_rounding") do
      v when v in @rounding_steps -> Decimal.new(v)
      _ -> Decimal.new(@rounding_default)
    end
  end

  @doc "Stores `timesheet.hours_per_day` (a number above 0 and at most 24, as text or number)."
  @spec put_hours_per_day(String.t(), term()) :: {:ok, Decimal.t()} | {:error, term()}
  def put_hours_per_day(prefix, value) when is_binary(prefix) do
    case parse_hours(value) do
      {:ok, d} -> put_key(prefix, "timesheet.hours_per_day", Decimal.to_string(d, :normal), d)
      :error -> {:error, :invalid_hours_per_day}
    end
  end

  @doc "Stores `timesheet.hours_rounding` (one of `0.01`, `0.25`, `0.5`, `1`)."
  @spec put_hours_rounding(String.t(), term()) :: {:ok, Decimal.t()} | {:error, term()}
  def put_hours_rounding(prefix, value) when is_binary(prefix) do
    if value in @rounding_steps,
      do: put_key(prefix, "timesheet.hours_rounding", value, Decimal.new(value)),
      else: {:error, :invalid_hours_rounding}
  end

  defp stored(prefix, key) do
    case Repo.get_by(TenantModule, [module_id: "hr", status: :active], prefix: prefix) do
      %TenantModule{settings: %{} = settings} -> Map.get(settings, key)
      _ -> nil
    end
  rescue
    _ -> nil
  end

  defp put_key(prefix, key, stored_value, result) do
    case Repo.get_by(TenantModule, [module_id: "hr", status: :active], prefix: prefix) do
      %TenantModule{} = row ->
        row
        |> TenantModule.settings_changeset(%{
          settings: Map.put(row.settings || %{}, key, stored_value)
        })
        |> Repo.update(prefix: prefix)
        |> case do
          {:ok, _} -> {:ok, result}
          {:error, _} = err -> err
        end

      nil ->
        {:error, :not_installed}
    end
  end

  # A number in (0, 24], at most two decimals; a text is bounded before it is parsed.
  defp parse_hours(v) when is_integer(v), do: parse_hours(Integer.to_string(v))
  defp parse_hours(v) when is_float(v), do: parse_hours(Float.to_string(v))

  defp parse_hours(v) when is_binary(v) and byte_size(v) <= 8 do
    case Decimal.parse(v) do
      {d, ""} ->
        if Decimal.compare(d, 0) == :gt and Decimal.compare(d, 24) != :gt and
             Decimal.equal?(d, Decimal.round(d, 2)),
           do: {:ok, d},
           else: :error

      _ ->
        :error
    end
  end

  defp parse_hours(_), do: :error

  defp offered?(kind), do: kind != "cancellation" and OrderKinds.known?(kind)
end

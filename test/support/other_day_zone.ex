defmodule Letflow.OtherDayZone do
  @moduledoc """
  Gives a tenant a time zone whose calendar day is NOT the UTC day right now (T-5571), so a test
  can tell "the day of the tenant" from "the day of the server" at every hour of the run.
  UTC+14 is a day ahead from 10:00 UTC on, UTC-11 a day behind before 11:00 UTC.
  """

  alias Letflow.Repo

  @doc "Sets the zone on the tenant and returns the tenant's day."
  @spec set!(Ecto.UUID.t()) :: Date.t()
  def set!(tenant_id) do
    {zone, shift_h} =
      if DateTime.utc_now().hour >= 10,
        do: {"Pacific/Kiritimati", 14},
        else: {"Pacific/Pago_Pago", -11}

    Repo.query!(
      "UPDATE tenants SET settings = coalesce(settings, '{}'::jsonb) || $1 WHERE id = $2",
      [%{"timezone" => zone}, Ecto.UUID.dump!(tenant_id)]
    )

    DateTime.utc_now() |> DateTime.add(shift_h * 3600, :second) |> DateTime.to_date()
  end
end

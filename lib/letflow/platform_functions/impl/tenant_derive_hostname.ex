defmodule Letflow.PlatformFunctions.Impl.TenantDeriveHostname do
  @moduledoc """
  The body of `tenant.derive_hostname` (owner D-270, BP-PLATFORM-43): the READ-ONLY step of
  `platform.register_tenant` (v6) that gives an EMPTY hostname its value.

    * a hostname was given (typed in the form or sent by an API door): nothing is derived and nothing
      is judged here; the value stays as it is and `hostname_derived` is `false` (an explicit host keeps
      the checks it has on its door);
    * no hostname and at least one allowed suffix
      (`Letflow.TenantProvisioner.Config.allowed_hostname_suffixes/0`): the output `hostname` is the
      short name, a dot and the FIRST suffix, after the same check a typed host gets
      (`Letflow.TenantProvisioner.Request.hostname/2`); `hostname_derived` is `true`. A refused derived
      value (a reserved short name, a label that is not a DNS label) is `platform_call_arg_invalid` and
      nothing is written;
    * no hostname and no allowed suffix: the hostname stays empty, `hostname_derived` is `false`.

  A tenant that already exists is not touched: the step writes nothing but the two outputs. It never
  raises (INV-8).
  """

  alias Letflow.TenantProvisioner.Config
  alias Letflow.TenantProvisioner.Request

  @max_bytes 255

  @spec run(map()) :: {:ok, map()} | {:error, :platform_call_arg_invalid}
  def run(%{inputs: inputs}) when is_map(inputs) do
    slug = Map.get(inputs, "slug")
    host = Map.get(inputs, "hostname")

    cond do
      not is_binary(slug) or byte_size(slug) > @max_bytes -> {:error, :platform_call_arg_invalid}
      host != nil and not is_binary(host) -> {:error, :platform_call_arg_invalid}
      is_binary(host) and byte_size(host) > @max_bytes -> {:error, :platform_call_arg_invalid}
      is_binary(host) and String.trim(host) != "" -> {:ok, %{"hostname_derived" => false}}
      true -> derive(slug)
    end
  end

  def run(_other), do: {:error, :platform_call_arg_invalid}

  defp derive(slug) do
    case Request.derive_hostname(slug, Config.allowed_hostname_suffixes()) do
      :none -> {:ok, %{"hostname_derived" => false}}
      {:ok, host} -> {:ok, %{"hostname" => host, "hostname_derived" => true}}
      {:error, _field} -> {:error, :platform_call_arg_invalid}
    end
  end
end

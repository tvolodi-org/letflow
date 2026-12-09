defmodule Letflow.PlatformFunctions.Impl.TenantDeriveHostnameTest do
  @moduledoc """
  D-270 (BP-PLATFORM-43): the body of `tenant.derive_hostname`. An empty hostname becomes the short
  name, a dot and the FIRST allowed suffix, after the same check a typed host gets; a typed host is
  left alone; no suffix leaves it empty. Reads the installation setting `allowed_hostname_suffixes`
  (faked here by the application env, restored on exit).
  """

  use ExUnit.Case, async: false

  alias Letflow.PlatformFunctions.Impl.TenantDeriveHostname
  alias Letflow.TenantProvisioner.Request

  setup do
    previous = Application.get_env(:letflow, Letflow.TenantProvisioner)

    on_exit(fn ->
      if previous,
        do: Application.put_env(:letflow, Letflow.TenantProvisioner, previous),
        else: Application.delete_env(:letflow, Letflow.TenantProvisioner)
    end)

    :ok
  end

  defp suffixes!(list) do
    previous = Application.get_env(:letflow, Letflow.TenantProvisioner) || []

    Application.put_env(
      :letflow,
      Letflow.TenantProvisioner,
      Keyword.put(previous, :allowed_hostname_suffixes, list)
    )
  end

  defp run(inputs), do: TenantDeriveHostname.run(%{inputs: inputs})

  test "D1 an explicit hostname is left as it is and is not marked derived" do
    suffixes!(["example.test"])

    assert {:ok, %{"hostname_derived" => false} = out} =
             run(%{"slug" => "shop", "hostname" => "mine.example.test"})

    refute Map.has_key?(out, "hostname")
  end

  test "D2 an empty hostname and one suffix: short name + dot + the suffix, marked derived" do
    suffixes!(["example.test"])

    for empty <- [nil, "", "   "] do
      inputs =
        if empty == nil, do: %{"slug" => "shop"}, else: %{"slug" => "shop", "hostname" => empty}

      assert {:ok, %{"hostname" => "shop.example.test", "hostname_derived" => true}} =
               run(inputs)
    end
  end

  test "D3 two suffixes: the FIRST of the list wins, the order of the list is not sorted" do
    suffixes!(["zeta.example.test", "alpha.example.test"])

    assert {:ok, %{"hostname" => "shop.zeta.example.test", "hostname_derived" => true}} =
             run(%{"slug" => "shop"})
  end

  test "D4 no allowed suffix: the hostname stays empty, nothing derived, no error" do
    suffixes!([])
    assert {:ok, out} = run(%{"slug" => "shop"})
    assert out == %{"hostname_derived" => false}
  end

  test "D5 a reserved short name and a label that is not a DNS label are refused, nothing is written" do
    suffixes!(["example.test"])

    assert {:error, :platform_call_arg_invalid} = run(%{"slug" => "admin"})
    assert {:error, :platform_call_arg_invalid} = run(%{"slug" => String.duplicate("a", 64)})
    assert {:error, :platform_call_arg_invalid} = run(%{"slug" => "bad_label"})
    assert {:error, :platform_call_arg_invalid} = run(%{"slug" => "a.b"})
  end

  test "D6 a missing, oversized or non-string input is refused without per-character work" do
    suffixes!(["example.test"])

    assert {:error, :platform_call_arg_invalid} = run(%{})
    assert {:error, :platform_call_arg_invalid} = run(%{"slug" => 7})
    assert {:error, :platform_call_arg_invalid} = run(%{"slug" => String.duplicate("a", 5000)})
    assert {:error, :platform_call_arg_invalid} = run(%{"slug" => "shop", "hostname" => 7})

    assert {:error, :platform_call_arg_invalid} =
             run(%{"slug" => "shop", "hostname" => String.duplicate("a", 5000)})

    assert {:error, :platform_call_arg_invalid} = run("not a map")
  end

  test "D7 the derived value is exactly what the API door rule accepts (Request.hostname/2)" do
    list = ["example.test"]
    assert {:ok, "shop.example.test"} = Request.derive_hostname("shop", list)
    assert {:ok, "shop.example.test"} = Request.hostname("shop.example.test", list)
    assert :none = Request.derive_hostname("shop", [])
    assert {:error, "hostname"} = Request.derive_hostname("www", list)
  end
end

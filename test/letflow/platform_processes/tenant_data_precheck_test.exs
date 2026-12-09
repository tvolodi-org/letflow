defmodule Letflow.PlatformProcesses.TenantDataPrecheckTest do
  @moduledoc """
  T-4268: every refusal of the tenant-creation form a person can fix is answered by the closed
  `{field, code}` pair before the completion, and nothing is written.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Identity
  alias Letflow.PlatformProcesses.TenantDataPrecheck

  @slug "t4268-form"
  @name "T-4268 Form Ltd"

  setup do
    previous = Application.get_env(:letflow, Letflow.TenantProvisioner)

    Application.put_env(
      :letflow,
      Letflow.TenantProvisioner,
      Keyword.put(previous || [], :allowed_hostname_suffixes, ["example.test"])
    )

    on_exit(fn ->
      if previous,
        do: Application.put_env(:letflow, Letflow.TenantProvisioner, previous),
        else: Application.delete_env(:letflow, Letflow.TenantProvisioner)
    end)

    :ok
  end

  defp form(overrides \\ %{}),
    do: Map.merge(%{"slug" => @slug, "name" => @name, "tenant_type" => "test"}, overrides)

  test "P0 a clean form passes" do
    assert :ok = TenantDataPrecheck.check_values(form())
    assert :ok = TenantDataPrecheck.check_values(form(%{"hostname" => "shop.example.test"}))
  end

  test "P1 a slug of another tenant is slug_taken; the same registration is not refused" do
    {:ok, _} = Identity.create_tenant(%{"slug" => @slug, "display_name" => @name})

    assert :ok = TenantDataPrecheck.check_values(form())

    assert {:error, {"slug", :slug_taken}} =
             TenantDataPrecheck.check_values(form(%{"name" => "Somebody Else"}))
  end

  test "P2 a reserved slug, an empty slug and a too long slug" do
    assert {:error, {"slug", :slug_reserved}} =
             TenantDataPrecheck.check_values(form(%{"slug" => "Admin"}))

    assert {:error, {"slug", :slug_invalid}} =
             TenantDataPrecheck.check_values(form(%{"slug" => ""}))

    assert {:error, {"slug", :slug_invalid}} =
             TenantDataPrecheck.check_values(form(%{"slug" => String.duplicate("a", 300)}))
  end

  test "P3 a hostname outside the allowed suffixes, a bare suffix, two labels or a reserved label" do
    for host <- ["shop.other.test", "example.test", "a.b.example.test", "www.example.test"] do
      assert {:error, {"hostname", :hostname_suffix}} =
               TenantDataPrecheck.check_values(form(%{"hostname" => host})),
             "host #{inspect(host)}"
    end

    assert {:error, {"hostname", :hostname_invalid}} =
             TenantDataPrecheck.check_values(form(%{"hostname" => 7}))
  end

  test "P3b with no allowed suffix configured every hostname is refused, as the API door does" do
    previous = Application.get_env(:letflow, Letflow.TenantProvisioner)

    Application.put_env(
      :letflow,
      Letflow.TenantProvisioner,
      Keyword.put(previous || [], :allowed_hostname_suffixes, [])
    )

    assert {:error, {"hostname", :hostname_no_suffix}} =
             TenantDataPrecheck.check_values(form(%{"hostname" => "shop.example.test"}))

    assert :ok = TenantDataPrecheck.check_values(form(%{"hostname" => ""}))
  end

  test "P3c the oversized slug is refused before any per-character work" do
    assert {:error, {"slug", :slug_invalid}} =
             TenantDataPrecheck.check_values(form(%{"slug" => String.duplicate("a", 5000)}))
  end

  test "P4 a hostname of another tenant is hostname_taken, the own one is not" do
    {:ok, tenant} = Identity.create_tenant(%{"slug" => "t4268-other", "display_name" => "Other"})

    {:ok, _} =
      Identity.create_onboarding(%{
        tenant_id: tenant.id,
        slug: tenant.slug,
        hostname: "taken.example.test"
      })

    assert {:error, {"hostname", :hostname_taken}} =
             TenantDataPrecheck.check_values(form(%{"hostname" => "Taken.example.test"}))

    assert :ok =
             TenantDataPrecheck.check_values(
               form(%{
                 "slug" => "t4268-other",
                 "name" => "Other",
                 "hostname" => "taken.example.test"
               })
             )
  end

  test "P5 a malformed e-mail" do
    assert {:error, {"admin_email", :email_invalid}} =
             TenantDataPrecheck.check_values(
               form(%{"admin_email" => "not an address", "realm_id" => "r"})
             )
  end

  test "P6 an e-mail without a realm while the provisioner is not wired" do
    refute Letflow.Signup.Provisioning.provisioner_ready?()

    assert {:error, {"admin_email", :provisioner_not_configured}} =
             TenantDataPrecheck.check_values(form(%{"admin_email" => "a@b.test"}))

    assert :ok =
             TenantDataPrecheck.check_values(
               form(%{"admin_email" => "a@b.test", "realm_id" => "r1"})
             )
  end

  test "P7 a task that is not the form, or no task at all, is not judged" do
    assert :ok = TenantDataPrecheck.check(Ecto.UUID.generate(), "t_nope", %{"slug" => "admin"})
    assert :ok = TenantDataPrecheck.check("not-a-uuid", "t_nope", %{"slug" => "admin"})
  end

  test "P8 the shipped register_tenant graph is recognised as the form's process" do
    {:ok, %Letflow.Definitions.Graph{nodes: nodes}} =
      Letflow.Definitions.Graph.from_map(Letflow.PlatformProcesses.DefinitionV5.graph())

    assert Enum.any?(nodes, fn
             %{attributes: %{"platform_call" => %{"function" => "tenant.validate"}}} -> true
             _ -> false
           end)

    assert TenantDataPrecheck.node_id() == "tenant_data"
  end

  describe "D-270 an empty hostname is judged as the derived one" do
    test "P5 empty hostname + a free derived host passes; a reserved or invalid label is refused" do
      assert :ok = TenantDataPrecheck.check_values(form(%{"hostname" => ""}))
      assert :ok = TenantDataPrecheck.check_values(form(%{"hostname" => "  "}))

      # the slug of 64 characters passes the slug rule; the derived label is not a DNS label
      long = String.duplicate("a", 64)

      assert {:error, {"hostname", :hostname_invalid}} =
               TenantDataPrecheck.check_values(form(%{"slug" => long}))
    end

    test "P6 a derived host bound to another tenant is hostname_taken" do
      {:ok, tenant} =
        Identity.create_tenant(%{"slug" => "t4283-other", "display_name" => "Other"})

      {:ok, _} =
        Identity.create_onboarding(%{
          tenant_id: tenant.id,
          slug: tenant.slug,
          hostname: "#{@slug}.example.test"
        })

      assert {:error, {"hostname", :hostname_taken}} = TenantDataPrecheck.check_values(form())
    end

    test "P7 a definition that does not derive (v5) leaves an empty hostname empty" do
      long = String.duplicate("a", 64)
      assert :ok = TenantDataPrecheck.check_values(form(%{"slug" => long}), false)
    end
  end
end

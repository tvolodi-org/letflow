defmodule Letflow.Modules.Hr.MountInstalledTest do
  @moduledoc """
  T-4554 (owner SR-14, step 4): a tenant that installed `org` and `hr` through the install
  route reaches an hr write route through the FULL pipeline and the module mount: the answer
  is not the mount's INV-5 404.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query
  import Plug.Conn
  import Plug.Test

  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Identity
  alias Letflow.Identity.User
  alias Letflow.ModuleConnCase, as: M
  alias Letflow.Repo
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])

  test "hr installed through the route: PUT /officers through the mount is not 404" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4554hr")

    on_exit(fn ->
      Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^t.tenant_id))
      Repo.delete_all(from(x in SolutionPackArtefactBase, where: x.tenant_id == ^t.tenant_id))
      Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^t.tenant_id))
    end)

    {:ok, _} = EventTypes.seed!(t.schema_name)
    assert install(t.tenant_id, "org").status == 201
    assert install(t.tenant_id, "hr").status == 201

    user =
      %User{}
      |> Ecto.Changeset.change(%{
        username: "t4554hr-#{Ecto.UUID.generate()}",
        display_name: "T4554 HR Admin",
        email: "t4554hr-#{Ecto.UUID.generate()}@example.com",
        password_hash: "__NO_PASSWORD_SET__",
        status: :active,
        auth_source: :internal
      })
      |> Repo.insert!(prefix: t.schema_name)

    {:ok, %{plaintext: plaintext}} =
      Identity.create_token(user.id, %{roles: ["TENANT_ADMIN"], expires_at: nil},
        prefix: t.schema_name
      )

    admin = %{
      user_id: user.id,
      plaintext: plaintext,
      slug: Repo.get!(Letflow.Identity.Tenant, t.tenant_id).slug
    }

    body = %{
      "officers" => [user.id],
      "reason" => "t4554",
      "idempotency_key" => "k-" <> Ecto.UUID.generate()
    }

    conn = M.call(:put, "/api/v1/modules/hr", "/officers", admin, body, "t-4554")
    assert conn.status == 200, "expected 200, got #{conn.status}: #{conn.resp_body}"
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4554 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4554-install-trace")
    |> Letflow.Routers.TenantModules.call(@install_opts)
  end
end

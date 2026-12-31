defmodule Letflow.Modules.Hr.AccessFileRoutesTest do
  @moduledoc """
  T-4645 (owner D-286, slice 1): the HR permissions are read from `priv/modules/hr/access.json`
  and nobody's access changed. Each case sends a real bearer token through `Letflow.Router`: a
  company administrator and a task worker are refused on an HR route without the grant and let in
  after the permission is given to the role they hold, and a refused caller of the concealed
  `HrOrdersSignRead` route is told "not found".

  `async: false`: tenant provisioning switches the sandbox to `:auto` and the install runs DDL.
  Invented users only (D-261).
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.TenantGrants
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Identity
  alias Letflow.Identity.User
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @employees "/api/v1/modules/hr/employees"
  @for_signature "/api/v1/modules/hr/orders-for-signature"

  setup do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t4645")

    on_exit(fn ->
      Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^t.tenant_id))
      Repo.delete_all(from(x in SolutionPackArtefactBase, where: x.tenant_id == ^t.tenant_id))
      Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^t.tenant_id))
    end)

    {:ok, _} = EventTypes.seed!(t.schema_name)
    for id <- ["org", "hr"], do: assert(install(t.tenant_id, id).status == 201)

    {:ok, t: t}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4645 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4645-install-trace")
    |> Letflow.Routers.TenantModules.call(Letflow.Routers.TenantModules.init([]))
  end

  defp token!(t, role) do
    n = System.unique_integer([:positive])

    user =
      %User{}
      |> User.create_changeset(%{
        "username" => "access#{n}",
        "email" => "access#{n}@example.test",
        "display_name" => "Invented Person #{n}"
      })
      |> Repo.insert!(prefix: t.schema_name)

    {:ok, %{plaintext: plaintext}} =
      Identity.create_token(user.id, %{roles: [role], expires_at: nil}, prefix: t.schema_name)

    {user, plaintext}
  end

  defp get(t, path, token) do
    conn(:get, path)
    |> put_req_header("authorization", "Bearer " <> token)
    |> put_req_header("x-tenant-slug", t.tenant.slug)
    |> Letflow.Router.call(Letflow.Router.init([]))
  end

  for role <- [:TENANT_ADMIN, :TASK_WORKER] do
    test "#{role}: refused on an HR route without the grant, let in after it", %{t: t} do
      role = unquote(role)
      {user, token} = token!(t, Atom.to_string(role))

      assert get(t, @employees, token).status == 403

      {:ok, _} = TenantGrants.put_role(t.schema_name, role, ["HrAccess"], %{user_id: user.id})

      assert get(t, @employees, token).status == 200
    end

    test "#{role}: the concealed route answers not found without the grant, 200 with it", %{t: t} do
      role = unquote(role)
      {user, token} = token!(t, Atom.to_string(role))

      assert get(t, @for_signature, token).status == 404

      # the other restricted permission of the module does not open it
      {:ok, _} = TenantGrants.put_role(t.schema_name, role, ["HrAccess"], %{user_id: user.id})
      assert get(t, @for_signature, token).status == 404

      {:ok, _} =
        TenantGrants.put_role(t.schema_name, role, ["HrOrdersSignRead"], %{user_id: user.id})

      assert get(t, @for_signature, token).status == 200
    end
  end
end

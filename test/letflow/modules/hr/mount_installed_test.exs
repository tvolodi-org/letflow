defmodule Letflow.Modules.Hr.MountInstalledTest do
  @moduledoc """
  T-4554 (owner SR-14, step 4): a tenant that installed `org` and `hr` through the install
  route reaches an hr route through the FULL pipeline and the module mount: the answer
  is not the mount's INV-5 404.

  T-4555 (owner D-276 point 1, 14 Dec 2026): the probe route of the original test was the HR
  officers route (`PUT /api/v1/modules/hr/officers`), which is GONE with the per-user list it
  belonged to. The probe is the employees route of the module now, and the caller holds
  `:HrAccess` through a ROLE (the normal model): the tenant administrator holds no HR
  permission until the tenant grants it to a role, so the test proves both halves -- without
  the grant the mount answers 403 (the module IS mounted, only the permission is missing) and
  with the grant it answers the route's own answer.
  """

  use Letflow.DataCase, async: false

  setup {Letflow.HrYearClock, :pin}

  import Ecto.Query
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.TenantGrants
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Records
  alias Letflow.Identity
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr
  alias Letflow.Modules.Org
  alias Letflow.Modules.TenantModule
  alias Letflow.ModuleConnCase, as: M
  alias Letflow.Repo
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])

  test "T2 a tenant below the module version: 503 module_upgrade_required, nothing written; after the upgrade served" do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t5145hr")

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
        username: "t5145hr-#{Ecto.UUID.generate()}",
        display_name: "T5145 HR Admin",
        email: "t5145hr-#{Ecto.UUID.generate()}@example.com",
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

    {:ok, _} =
      TenantGrants.put_role(t.schema_name, :TENANT_ADMIN, ["HrAccess"], %{user_id: user.id})

    row = Repo.get_by!(TenantModule, [module_id: "hr"], prefix: t.schema_name)
    current = row.version
    row |> Ecto.Changeset.change(%{version: "0.12.0"}) |> Repo.update!(prefix: t.schema_name)

    read = M.call(:get, "/api/v1/modules/hr", "/employees", admin, %{}, "t-5145")
    assert read.status == 503, read.resp_body
    assert read.resp_body =~ "module_upgrade_required"

    cid = draft_contract!(t.schema_name)
    post = M.call(:post, "/api/v1/modules/hr", "/contracts/#{cid}/approve", admin, %{}, "t-5145")
    assert post.status == 503, post.resp_body
    assert post.resp_body =~ "module_upgrade_required"

    q =
      from(r in Letflow.Entities.Record.Latest,
        where: r.entity_type == "hr_contract_register",
        select: count(r.record_id)
      )

    assert Repo.one(q, prefix: t.schema_name) == 0

    # The upgrade: the stored version reaches the module's own (no data step is needed).
    row = Repo.get_by!(TenantModule, [module_id: "hr"], prefix: t.schema_name)
    row |> Ecto.Changeset.change(%{version: current}) |> Repo.update!(prefix: t.schema_name)

    served = M.call(:get, "/api/v1/modules/hr", "/employees", admin, %{}, "t-5145")
    assert served.status == 200, served.resp_body

    approved =
      M.call(:post, "/api/v1/modules/hr", "/contracts/#{cid}/approve", admin, %{}, "t-5145")

    assert approved.status == 200, approved.resp_body
    assert Repo.one(q, prefix: t.schema_name) == 1
  end

  # A real draft contract of an invented card (the approval needs the card and the contract).
  defp draft_contract!(schema) do
    n = System.unique_integer([:positive])
    o = fn -> %{actor_id: Ecto.UUID.generate(), idempotency_key: Ecto.UUID.generate()} end

    {:ok, company} =
      Org.create_legal_entity(
        schema,
        %{
          "code" => "LE#{n}",
          "name" => "Company #{n}",
          "bin" => String.pad_leading("#{n}", 12, "1")
        },
        o.()
      )

    {:ok, site} =
      Org.create_site(
        schema,
        %{"code" => "S#{n}", "name" => "Site", "legal_entity_id" => company["record_id"]},
        o.()
      )

    {:ok, unit} =
      Org.create_unit(
        schema,
        %{
          "code" => "U#{n}",
          "name" => "Unit",
          "legal_entity_id" => company["record_id"],
          "site_id" => site["record_id"]
        },
        o.()
      )

    {:ok, position} =
      Org.create_position(
        schema,
        %{"code" => "P#{n}", "name" => "Engineer", "org_unit_id" => unit["record_id"]},
        o.()
      )

    {:ok, employee} =
      Org.create_employee(
        schema,
        %{
          "code" => "E#{n}",
          "full_name" => "Invented Person #{n}",
          "org_unit_id" => unit["record_id"]
        },
        o.()
      )

    card =
      put!(schema, "hr_employee_card", %{
        "org_employee_id" => employee["record_id"],
        "surname" => "Testov",
        "name" => "Invented",
        "gender" => "male",
        "status" => "working"
      })

    put!(schema, "hr_contract", %{
      "employee_id" => card,
      "contract_date" => "2026-03-01",
      "kind" => "open_ended",
      "start_date" => "2026-03-15",
      "position_id" => position["record_id"],
      "unit_id" => unit["record_id"],
      "work_place" => "Almaty",
      "salary" => 150_000,
      "state" => "draft"
    })
  end

  defp put!(schema, type, fv) do
    attrs = %{
      entity_type: type,
      field_values: fv,
      actor_id: Ecto.UUID.generate(),
      idempotency_key: Ecto.UUID.generate()
    }

    # scope-all: SEC-518-R1 (test fixture: invented record)
    {:ok, %{record: r}} = Records.create_record(attrs, schema, ManagedTypes.owner_for!(Hr))
    r.record_id
  end

  test "hr installed through the route: an hr route through the mount is not 404" do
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

    # The tenant administrator holds no HR permission until the tenant grants it to a role
    # (owner D-276 point 1). Without the grant the module IS mounted and the edge answers 403,
    # never the mount's INV-5 404.
    without = M.call(:get, "/api/v1/modules/hr", "/employees", admin, %{}, "t-4554")
    assert without.status == 403, "expected 403, got #{without.status}: #{without.resp_body}"

    {:ok, _} =
      TenantGrants.put_role(t.schema_name, :TENANT_ADMIN, ["HrAccess"], %{user_id: user.id})

    listed = M.call(:get, "/api/v1/modules/hr", "/employees", admin, %{}, "t-4554")

    assert listed.status == 200, "expected 200, got #{listed.status}: #{listed.resp_body}"
    assert M.json(listed)["items"] == []

    # A write route of the same mount answers its own refusal (the card wants its fields), not
    # the mount's 404 and not the permission's 403.
    created = M.call(:post, "/api/v1/modules/hr", "/employees", admin, %{}, "t-4554")

    assert created.status == 422, "expected 422, got #{created.status}: #{created.resp_body}"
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

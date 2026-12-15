defmodule Letflow.Modules.Hr.SignersTest do
  @moduledoc """
  T-4408 (HR slice H1, build task B5; design `docs/bp/hr/h1-module-shell.md` 4.1, 4.4, 5): the
  Company signer with a date range, through the two `:HrAccess` routes and `signer_on/3`.

  Tests: S-1 the period is written open and read back; S-2 a second signer from a later date
  closes the open period the day before, in one write; S-3 an overlapping date and a date before
  the open period are refused 422 and nothing is written; S-4 the field refusals write nothing;
  S-5 `signer_on/3` answers the signer of a date and none for a date without one; S-6 no
  `:HrAccess` is 403 and another tenant never sees the periods (INV-10); S-7 the audit lines
  carry the field names, never the values.

  `async: false`: tenant provisioning switches the sandbox to `:auto`. Invented people only
  (D-261).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Audit
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.Record.Latest
  alias Letflow.Identity.User
  alias Letflow.Modules.Hr.Router, as: HrRouter
  alias Letflow.Modules.Hr.Signers
  alias Letflow.Modules.Org
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @install_opts Letflow.Routers.TenantModules.init([])
  @hr_opts HrRouter.init([])

  setup do
    a = TenantFixture.provisioned_tenant!(slug_prefix: "t4408-a")
    b = TenantFixture.provisioned_tenant!(slug_prefix: "t4408-b")

    on_exit(fn ->
      for t <- [a, b] do
        Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(x in SolutionPackArtefactBase, where: x.tenant_id == ^t.tenant_id))
        Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^t.tenant_id))
      end
    end)

    for t <- [a, b] do
      {:ok, _} = EventTypes.seed!(t.schema_name)
      assert install(t.tenant_id, "org").status == 201
      assert install(t.tenant_id, "hr").status == 201
    end

    officer = user!(a.schema_name)
    grant!(a.schema_name, :TASK_WORKER, ["HrAccess"])

    company = company!(a.schema_name, "C-A", "123456789012")
    other_company = company!(b.schema_name, "C-B", "123456789013")

    {:ok, a: a, b: b, officer: officer, company: company, other_company: other_company}
  end

  defp install(tenant_id, module_id) do
    conn(:post, "/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-4408 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t4408-install-trace")
    |> Letflow.Routers.TenantModules.call(@install_opts)
  end

  defp user!(schema) do
    n = System.unique_integer([:positive])

    %User{}
    |> User.create_changeset(%{
      "username" => "officer#{n}",
      "email" => "officer#{n}@example.test",
      "display_name" => "Invented Person #{n}"
    })
    |> Repo.insert!(prefix: schema)
  end

  # The tenant administrator grants a role its permissions (T-4555: the normal model).
  defp grant!(schema, role, permissions) do
    {:ok, _} =
      Letflow.Api.TenantGrants.put_role(schema, role, permissions, %{
        user_id: Ecto.UUID.generate(),
        credential: "test",
        trace_id: "t4408-grant-trace"
      })
  end

  defp company!(schema, code, bin) do
    {:ok, company} =
      Org.create_legal_entity(
        schema,
        %{"code" => code, "name" => "Company #{code}", "bin" => bin},
        %{actor_id: Ecto.UUID.generate(), idempotency_key: "t4408-company-#{code}"}
      )

    company
  end

  defp hr(t, method, path, roles, body \\ %{}, user_id \\ Ecto.UUID.generate()) do
    conn(method, path)
    |> Map.put(:body_params, if(method == :get, do: %{}, else: body))
    |> Map.put(:query_string, if(method == :get, do: URI.encode_query(body), else: ""))
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{user_id: user_id, tenant_id: t.tenant_id, roles: roles})
    |> assign(:scoped_opts, prefix: t.schema_name)
    |> assign(:trace_id, "t4408-trace")
    |> HrRouter.call(@hr_opts)
  end

  defp as_officer(ctx, method, path, body \\ %{}),
    do: hr(ctx.a, method, path, ["TASK_WORKER"], body, ctx.officer.id)

  defp json(conn), do: Letflow.ModuleConnCase.json(conn)

  defp reason(conn), do: Jason.decode!(conn.resp_body)["reason"]

  defp signer(ctx, extra \\ %{}) do
    Map.merge(
      %{
        "legal_entity_id" => ctx.company["record_id"],
        "name" => "Invented Director",
        "title" => "Director",
        "valid_from" => "2026-01-01"
      },
      extra
    )
  end

  defp count(t, type),
    do:
      Repo.aggregate(from(l in Latest, where: l.entity_type == ^type), :count,
        prefix: t.schema_name
      )

  test "S-1: the period is written open and read back", ctx do
    conn = as_officer(ctx, :post, "/signers", signer(ctx))
    assert conn.status == 201, conn.resp_body
    period = json(conn)
    assert period["legal_entity_id"] == ctx.company["record_id"]
    assert period["name"] == "Invented Director"
    assert period["title"] == "Director"
    assert period["valid_from"] == "2026-01-01"
    refute Map.has_key?(period, "valid_to")
    assert count(ctx.a, "hr_company_signer") == 1

    listed = json(as_officer(ctx, :get, "/signers"))
    assert length(listed["items"]) == 1
    assert hd(listed["items"])["record_id"] == period["record_id"]

    # the shape of the answer is the fields of the period and the record id, as the card and the
    # order answers carry (the type is not part of it)
    refute Map.has_key?(period, "entity_type")
    refute Map.has_key?(hd(listed["items"]), "entity_type")

    filtered =
      json(as_officer(ctx, :get, "/signers", %{"legal_entity_id" => ctx.company["record_id"]}))

    assert length(filtered["items"]) == 1

    assert json(as_officer(ctx, :get, "/signers", %{"legal_entity_id" => Ecto.UUID.generate()}))[
             "items"
           ] == []

    assert as_officer(ctx, :get, "/signers", %{"legal_entity_id" => "nope"}).status == 422
  end

  test "S-2: a second signer from a later date closes the open period the day before", ctx do
    first = json(as_officer(ctx, :post, "/signers", signer(ctx)))

    second =
      json(as_officer(ctx, :post, "/signers", signer(ctx, %{"valid_from" => "2026-06-01"})))

    assert second["valid_from"] == "2026-06-01"
    assert count(ctx.a, "hr_company_signer") == 2

    periods = json(as_officer(ctx, :get, "/signers"))["items"]
    assert length(periods) == 2

    closed = Enum.find(periods, &(&1["record_id"] == first["record_id"]))
    assert closed["valid_to"] == "2026-05-31"

    open = Enum.find(periods, &(&1["record_id"] == second["record_id"]))
    refute Map.has_key?(open, "valid_to")
  end

  test "S-3: an overlapping date and a date before the open period write nothing", ctx do
    assert as_officer(ctx, :post, "/signers", signer(ctx)).status == 201

    assert as_officer(ctx, :post, "/signers", signer(ctx, %{"valid_from" => "2026-06-01"})).status ==
             201

    for date <- ["2026-06-01", "2026-03-01", "2025-01-01"] do
      conn = as_officer(ctx, :post, "/signers", signer(ctx, %{"valid_from" => date}))
      assert conn.status == 422, date
      assert reason(conn) == "signer_period_overlap", date
    end

    assert count(ctx.a, "hr_company_signer") == 2
  end

  test "S-4: the field refusals write nothing", ctx do
    for extra <- [
          %{"name" => ""},
          %{"title" => nil},
          %{"valid_from" => "not-a-date"},
          %{"valid_from" => "2026-1-1"},
          %{"name" => String.duplicate("x", 201)},
          %{"unknown_key" => "x"},
          %{"valid_to" => "2026-12-31"}
        ] do
      assert as_officer(ctx, :post, "/signers", signer(ctx, extra)).status == 422, inspect(extra)
    end

    assert as_officer(ctx, :post, "/signers", signer(ctx, %{"legal_entity_id" => "nope"})).status ==
             422

    assert as_officer(ctx, :post, "/signers", signer(ctx, %{"legal_entity_id" => nil})).status ==
             422

    assert count(ctx.a, "hr_company_signer") == 0
  end

  test "S-5: signer_on/3 answers the signer of a date and none for a date without one", ctx do
    assert as_officer(ctx, :post, "/signers", signer(ctx)).status == 201

    assert as_officer(ctx, :post, "/signers", signer(ctx, %{"valid_from" => "2026-06-01"})).status ==
             201

    company = ctx.company["record_id"]

    assert {:ok, first} = Signers.signer_on(ctx.a.schema_name, company, ~D[2026-03-01])
    assert first["valid_from"] == "2026-01-01"
    assert first["valid_to"] == "2026-05-31"

    assert {:ok, second} = Signers.signer_on(ctx.a.schema_name, company, ~D[2026-07-01])
    assert second["valid_from"] == "2026-06-01"

    assert {:error, :not_found} = Signers.signer_on(ctx.a.schema_name, company, ~D[2025-12-31])

    assert {:error, {:field_invalid, "date"}} =
             Signers.signer_on(ctx.a.schema_name, company, "not-a-date")

    assert {:error, :not_found} =
             Signers.signer_on(ctx.a.schema_name, Ecto.UUID.generate(), ~D[2026-03-01])

    # another tenant never reads the signer of this one (INV-10)
    assert {:error, :not_found} =
             Signers.signer_on(ctx.b.schema_name, company, ~D[2026-03-01])
  end

  test "S-6: no HrAccess is 403 and another tenant never sees the periods (INV-10)", ctx do
    assert as_officer(ctx, :post, "/signers", signer(ctx)).status == 201

    for roles <- [[], ["TENANT_ADMIN"], ["TENANT_AUDITOR"]] do
      assert hr(ctx.a, :get, "/signers", roles).status == 403, inspect(roles)
      assert hr(ctx.a, :post, "/signers", roles, signer(ctx)).status == 403, inspect(roles)
    end

    other = user!(ctx.b.schema_name)
    grant!(ctx.b.schema_name, :TASK_WORKER, ["HrAccess"])

    assert json(hr(ctx.b, :get, "/signers", ["TASK_WORKER"], %{}, other.id))["items"] == []

    assert hr(ctx.b, :post, "/signers", ["TASK_WORKER"], signer(ctx), other.id).status == 404
    assert count(ctx.a, "hr_company_signer") == 1
    assert count(ctx.b, "hr_company_signer") == 0
  end

  test "S-7: the audit lines carry the field names, never the values", ctx do
    assert as_officer(ctx, :post, "/signers", signer(ctx)).status == 201

    assert as_officer(ctx, :post, "/signers", signer(ctx, %{"valid_from" => "2026-06-01"})).status ==
             201

    {:ok, %{items: items}} =
      Audit.list_entries(%{
        prefix: ctx.a.schema_name,
        page_size: 100,
        resource_type: "hr_company_signer"
      })

    actions = Enum.map(items, & &1.action)
    assert "hr_company_signer.created" in actions
    assert "hr_company_signer.closed" in actions
    refute inspect(items) =~ "Invented Director"
  end
end

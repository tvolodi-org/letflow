defmodule Letflow.Documents.PrintLanguagesRoutesTest do
  @moduledoc """
  T-5464: the server says which languages of a form come out of ONE file, and the two routes
  that carry the answer are read with real rows of the tenant.

  The rows are the company's own copies of a form, written through the write path of the
  templates (`OfficialFormTemplates.upload/4` and `activate/5`): a draft and a retired row do
  not count, an active row does. So the answer is the one the print path reads
  (`OfficialFormTemplates.active_rows/2`).

  The two routes: `GET /api/v1/modules/hr/employees/print-languages` (the print dialog of the
  documents of a card) and `GET /api/v1/documents/official-form-templates` (the Official forms
  screen).

  `async: false` (a provisioned tenant and committed writes).
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.TenantGrants
  alias Letflow.CompanyTemplateFixture, as: C
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Documents.OfficialFormTemplates, as: OFT
  alias Letflow.Entities.EventTypes
  alias Letflow.FormTemplateDocx, as: D
  alias Letflow.Identity.User
  alias Letflow.Routers.Documents, as: DocumentsRouter
  alias Letflow.Routers.Modules, as: ModulesRouter
  alias Letflow.Routers.TenantModules
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning.ColumnPromotion

  @documents_opts DocumentsRouter.init([])
  @install_opts TenantModules.init([])

  @contract "hr_contract"
  @layout_form "hr_app_hire"
  @actor "0d5f6f55-5a3c-4b2e-9a27-6a7d7a4a1c11"
  @locales ["ru", "kk"]

  setup do
    t = TenantFixture.provisioned_tenant!(slug_prefix: "t5464-pl")

    # The rows of the install of the modules block the drop of the tenant, so they go first.
    on_exit(fn ->
      Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^t.tenant_id))
      Repo.delete_all(from(x in SolutionPackArtefactBase, where: x.tenant_id == ^t.tenant_id))
      Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^t.tenant_id))
    end)

    {:ok, _} = EventTypes.seed!(t.schema_name)
    assert install(t.tenant_id, "org").status == 201
    assert install(t.tenant_id, "hr").status == 201

    # The Chief HR Officer: the HR permission is in no catch-all, it is granted to a role.
    officer = user!(t.schema_name)

    {:ok, _} =
      TenantGrants.put_role(t.schema_name, :TASK_WORKER, ["HrAccess"], %{user_id: officer.id})

    # The tenant administrator: the Official forms screen is his (OfficialFormTemplatesManage).
    admin = user!(t.schema_name)

    {:ok, t: t, officer: officer.id, admin: admin.id}
  end

  # -- the two routes -----------------------------------------------------------------------

  test "no copy of the company: the labour contract is one file for both languages", ctx do
    {print, list} = answers(ctx)

    assert print[@contract] == @locales
    assert print[@layout_form] == []
    assert list[@contract] == @locales
    assert list[@layout_form] == []
  end

  test "an active copy of one language only: the language is asked", ctx do
    C.active!(ctx.t.schema_name, @contract, "ru")

    {print, list} = answers(ctx)

    assert print[@contract] == []
    assert list[@contract] == []
  end

  test "a draft copy of one language does not count", ctx do
    {:ok, _row} = upload(ctx, @contract, "ru")

    {print, list} = answers(ctx)

    assert print[@contract] == @locales
    assert list[@contract] == @locales
  end

  test "a retired copy of one language does not count", ctx do
    {:ok, row} = upload(ctx, @contract, "ru")
    {:ok, _row} = OFT.activate(ctx.t.schema_name, row.id, %{reason_code: "go_live"}, @actor)
    {:ok, _row} = OFT.retire(ctx.t.schema_name, row.id, %{reason_code: "gone"}, @actor)

    {print, list} = answers(ctx)

    assert print[@contract] == @locales
    assert list[@contract] == @locales
  end

  test "an active copy of both languages of the shipped form: one file for both languages", ctx do
    C.active!(ctx.t.schema_name, @contract, "default")

    {print, list} = answers(ctx)

    assert print[@contract] == @locales
    assert list[@contract] == @locales
  end

  test "an active copy of both languages of a layout form: the language is asked", ctx do
    # The copy of both languages of a layout form is the language-free starter: the print fills
    # it in the asked language, so the paper changes with the language.
    C.active!(ctx.t.schema_name, @layout_form, "default")

    {print, list} = answers(ctx)

    assert print[@layout_form] == []
    assert list[@layout_form] == []
    assert print[@contract] == @locales
  end

  # -- helpers ------------------------------------------------------------------------------

  # The answer of the print route of the card documents and the answer of the Official forms
  # screen: the same languages, read through the two routes that carry them.
  defp answers(ctx) do
    printed = hr_call(ctx, ctx.officer, "/employees/print-languages")
    assert printed.status == 200, printed.resp_body
    forms = json(printed)["forms"]

    listed = documents_call(ctx, ctx.admin, "/official-form-templates")
    assert listed.status == 200, listed.resp_body
    templates = json(listed)["print_languages"]

    {forms, templates}
  end

  defp upload(ctx, form, locale) do
    OFT.upload(
      ctx.t.schema_name,
      %{form: form, locale: locale, bytes: D.valid(form) |> D.zip()},
      @actor
    )
  end

  defp json(conn), do: Jason.decode!(conn.resp_body)

  # The route of the card documents, through the mount of the modules
  # (`GET /api/v1/modules/hr/employees/print-languages`).
  defp hr_call(ctx, user_id, path) do
    :get
    |> conn("/hr" <> path)
    |> assign(:auth_context, %{
      user_id: user_id,
      tenant_id: ctx.t.tenant_id,
      roles: ["TASK_WORKER"]
    })
    |> assign(:trace_id, "t5464-trace")
    |> ModulesRouter.call([])
  end

  defp documents_call(ctx, user_id, path) do
    :get
    |> conn(path)
    |> assign(:auth_context, %{
      user_id: user_id,
      tenant_id: ctx.t.tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t5464-trace")
    |> DocumentsRouter.call(@documents_opts)
  end

  defp install(tenant_id, module_id) do
    :post
    |> conn("/")
    |> Map.put(:body_params, %{"module_id" => module_id, "rationale" => "T-5464 install"})
    |> put_req_header("content-type", "application/json")
    |> assign(:auth_context, %{
      user_id: Ecto.UUID.generate(),
      tenant_id: tenant_id,
      roles: ["TENANT_ADMIN"]
    })
    |> assign(:trace_id, "t5464-install-trace")
    |> TenantModules.call(@install_opts)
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
end

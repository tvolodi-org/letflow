Code.require_file("org_fixture.exs", __DIR__)

defmodule Letflow.Modules.Org.UnitCreateRefsTest do
  @moduledoc """
  T-4554 (owner SR-14): POST /api/v1/modules/org/units on a tenant with org installed and an
  empty org answers 404. Proof of WHICH 404: it is not the module mount (the module IS active);
  it is the org router's INV-5 rendering of `site_not_found` / `legal_entity_not_found`, because
  the web form sends empty `legal_entity_id` / `site_id` when nothing is picked. With the refs
  present the create answers 201.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Identity
  alias Letflow.Identity.User
  alias Letflow.ModuleConnCase, as: M
  alias Letflow.OrgFixture
  alias Letflow.Repo

  @base "/api/v1/modules/org"

  setup do
    ctx = OrgFixture.installed_tenant!("t4554")

    user =
      %User{}
      |> Ecto.Changeset.change(%{
        username: "t4554-user-#{Ecto.UUID.generate()}",
        display_name: "T4554 Admin",
        email: "t4554-#{Ecto.UUID.generate()}@example.com",
        password_hash: "__NO_PASSWORD_SET__",
        status: :active,
        auth_source: :internal
      })
      |> Repo.insert!(prefix: ctx.schema)

    {:ok, %{plaintext: plaintext}} =
      Identity.create_token(user.id, %{roles: ["TENANT_ADMIN"], expires_at: nil},
        prefix: ctx.schema
      )

    %{ctx: ctx, admin: %{user_id: user.id, plaintext: plaintext, slug: ctx.slug}}
  end

  defp post(admin, path, body),
    do:
      M.call(
        :post,
        @base,
        path,
        admin,
        Map.put(body, "idempotency_key", "k-" <> Ecto.UUID.generate()),
        "t-4554"
      )

  test "empty org, form body with empty refs: 404 from the org router (not the mount)", %{
    admin: admin
  } do
    # the module is active: a legal-entity create on the same tenant works
    assert post(admin, "/legal-entities", %{
             "code" => "LE1",
             "name" => "C",
             "bin" => "777777777777"
           }).status == 201

    body = %{"code" => "U1", "name" => "Unit", "legal_entity_id" => "", "site_id" => ""}
    conn = post(admin, "/units", body)
    assert conn.status == 404
    assert conn.resp_body =~ "not-found"
  end

  test "no legal entity and no site at all: unknown refs answer the same 404", %{admin: admin} do
    body = %{
      "code" => "U2",
      "name" => "Unit",
      "legal_entity_id" => Ecto.UUID.generate(),
      "site_id" => Ecto.UUID.generate()
    }

    assert post(admin, "/units", body).status == 404
  end

  test "refs present: 201", %{admin: admin} do
    le =
      M.json(
        post(admin, "/legal-entities", %{"code" => "LE2", "name" => "C", "bin" => "777777777778"})
      )["record_id"]

    site =
      M.json(post(admin, "/sites", %{"code" => "S2", "name" => "S", "legal_entity_id" => le}))[
        "record_id"
      ]

    body = %{"code" => "U3", "name" => "Unit", "legal_entity_id" => le, "site_id" => site}
    assert post(admin, "/units", body).status == 201
  end
end

defmodule Letflow.Routers.DocumentsOfficialFormConstantsTest do
  @moduledoc """
  T-5365: the four `/documents/official-form-constants` routes of `Letflow.Routers.Documents`,
  their permission `:OfficialFormTemplatesManage`, and the constants group of the field picker.
  `async: false`: provisioned tenants and committed writes.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Support.ScopeOnFixture, as: On
  alias Letflow.Support.ScopedGrantsFixture, as: S

  @router Letflow.Routers.Documents
  @base "/official-form-constants"
  @absent "00000000-0000-4000-8000-000000000000"

  setup do
    {:ok, fx: S.tenant!("t5365-rt")}
  end

  defp call(fx, method, path, body \\ %{}, roles \\ ["TENANT_ADMIN"]),
    do: On.call(@router, method, path, fx, fx.admin.id, roles, :off, body)

  defp json(conn), do: Jason.decode!(conn.resp_body)

  test "create, list with the clash mark, update, delete", %{fx: fx} do
    created = call(fx, :post, @base, %{"name" => "org_name", "value" => "Acme"})
    assert created.status == 201
    assert %{"id" => id, "replaces_system_value" => true} = json(created)

    own = call(fx, :post, @base, %{"name" => "work_schedule", "value_ru" => "9-18"})
    assert %{"replaces_system_value" => false} = json(own)

    listed = call(fx, :get, @base)
    assert listed.status == 200

    assert Enum.map(json(listed)["constants"], &{&1["name"], &1["replaces_system_value"]}) ==
             [{"org_name", true}, {"work_schedule", false}]

    updated = call(fx, :put, "#{@base}/#{id}", %{"name" => "org_name", "value_kk" => "KK"})
    assert updated.status == 200
    assert %{"value" => nil, "value_kk" => "KK"} = json(updated)

    assert call(fx, :delete, "#{@base}/#{id}").status == 204
    assert call(fx, :delete, "#{@base}/#{id}").status == 404
    assert call(fx, :put, "#{@base}/#{@absent}", %{"name" => "x"}).status == 404
    assert call(fx, :delete, "#{@base}/not-a-uuid").status == 404
  end

  test "a refusal names the field and a code, never the text sent", %{fx: fx} do
    conn = call(fx, :post, @base, %{"name" => "Bad.Name", "value" => "SENTINEL"})
    assert conn.status == 422
    assert json(conn)["errors"] == [%{"field" => "name", "code" => "invalid_name"}]
    refute conn.resp_body =~ "SENTINEL"
    refute conn.resp_body =~ "Bad.Name"

    for body <- [%{}, [1], "x"] do
      assert call(fx, :post, @base, body).status == 422, inspect(body)
    end
  end

  test "a role without the permission is refused on every route", %{fx: fx} do
    for {method, path} <- [
          {:get, @base},
          {:post, @base},
          {:put, "#{@base}/#{@absent}"},
          {:delete, "#{@base}/#{@absent}"}
        ] do
      assert call(fx, method, path, %{}, ["TASK_WORKER"]).status == 403, "#{method} #{path}"
    end
  end

  test "the field picker leads with the company's constants", %{fx: fx} do
    before = call(fx, :get, "/official-form-templates/fields/z2")
    refute Enum.any?(json(before)["groups"], &(&1["group"] == "constants"))

    call(fx, :post, @base, %{"name" => "work_schedule", "value" => "9-18", "value_kk" => "KK"})
    conn = call(fx, :get, "/official-form-templates/fields/z2")

    assert [%{"group" => "constants", "entries" => [entry]} | _] = json(conn)["groups"]

    assert entry["placeholder"] == "{{work_schedule}}"
    assert entry["localized"] == ["{{work_schedule.kk}}", "{{work_schedule.ru}}"]
    assert entry["caption"] == %{"ru" => "9-18", "kk" => "KK", "en" => "9-18"}
  end
end

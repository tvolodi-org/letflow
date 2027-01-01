defmodule Letflow.Routers.EntitiesDefinitionsActiveSelfServiceTest do
  @moduledoc """
  IMPL-526-A (REQ-526, ruling SEC-526-R01; design
  `lib/letflow/design/req526-entity-definitions-self-service.md` section 5): `GET
  /entities/definitions/active/:name` is `:self_service` and shapes its answer by the caller's
  `EntitiesQuery` scope set BEFORE any row is read, through the full router on the
  `fixture_scoped` tenant stored as `on`.

  `async: false`: a dedicated provisioned OIDC tenant, committed writes, the VM-global `:oidc`
  config swap and VM-global telemetry handlers.
  """

  use Letflow.DataCase, async: false

  alias Letflow.Entities.Definitions
  alias Letflow.Entities.ScopeDeclarations
  alias Letflow.Support.PlatformTenantFixture, as: Fixture
  alias Letflow.Support.ScopeEnforcementFixture
  alias Letflow.Support.ScopeSetFixture, as: F
  alias Letflow.Support.ScopeWritesFixture, as: W
  alias Letflow.Support.ScopedGrantsFixture, as: S

  @base "/api/v1/entities/definitions"
  # three declared types: a column, tenant-wide, and a managed column type
  @queryable ["scoped_item", "scoped_master", "scoped_managed_item"]
  @undeclared "plain_widget"
  @ghost "ghost_type"

  setup do
    fx = W.provision!("impl526a")
    active!(fx.schema_name, @undeclared)
    {:ok, fx: Map.put(fx, :admin_token, Fixture.mint_token!(fx, [W.role()]))}
  end

  defp active!(schema, name) do
    {:ok, definition} =
      Definitions.create_definition(
        %{
          definition: %{
            name: name,
            display_name: name,
            fields: [%{name: "name", type: :string, queried: true}]
          },
          created_by: Ecto.UUID.generate()
        },
        schema
      )

    {:ok, _active} =
      Definitions.activate_definition(definition.name, Ecto.UUID.generate(), "go-live", schema)

    definition
  end

  # an `entity_type_restrictions` row and no grant: TypeAccess hides the type (REQ-394)
  defp restrict!(schema, entity_type) do
    now = NaiveDateTime.utc_now()
    row = %{id: Ecto.UUID.bingenerate(), entity_type: entity_type}

    {1, _} =
      Letflow.Repo.insert_all(
        "entity_type_restrictions",
        [Map.merge(row, %{inserted_at: now, updated_at: now})],
        prefix: schema
      )

    :ok
  end

  defp path(name), do: @base <> "/active/" <> name
  defp scoped_get(fx, name), do: W.request(fx, :get, path(name), nil)
  defp admin_get(fx, name), do: W.admin_request(fx, :get, path(name), nil)

  # the one answer for a name the caller may not see: that of a name with no definition
  defp absent(fx), do: fx |> scoped_get(@ghost) |> W.norm()

  defp shape(%{} = map), do: Map.new(map, fn {key, value} -> {key, shape(value)} end)
  defp shape(list) when is_list(list), do: :list
  defp shape(value) when is_binary(value), do: :string
  defp shape(value) when is_integer(value), do: :integer
  defp shape(value), do: value

  describe "AC 4: a scoped holder reads a type it may query" do
    test "200 with the body of the tenant-wide holder, for each declared kind", %{fx: fx} do
      for name <- @queryable do
        scoped = scoped_get(fx, name)
        admin = admin_get(fx, name)

        assert scoped.status == 200, name
        assert admin.status == 200, name
        assert W.json(scoped)["name"] == name
        assert shape(W.json(scoped)) == shape(W.json(admin)), name
        assert W.json(scoped) == W.json(admin), name
      end
    end

    test "a type the tenant itself declared (REQ-635) is queryable too", %{fx: fx} do
      assert W.norm(scoped_get(fx, @undeclared)) == absent(fx)

      {:ok, _} =
        ScopeDeclarations.put_audited(
          %{"entity_type" => @undeclared, "kind" => "tenant_wide"},
          %{user_id: fx.user_id},
          fx.schema_name
        )

      assert scoped_get(fx, @undeclared).status == 200
    end
  end

  describe "AC 5: a type the caller may not query answers as a nonexistent name" do
    test "an existing undeclared type", %{fx: fx} do
      assert admin_get(fx, @undeclared).status == 200

      assert {404, _headers, _body} = absent(fx)
      assert W.norm(scoped_get(fx, @undeclared)) == absent(fx)
    end

    test "a declared type while the EntitiesQuery set is :none", %{fx: fx} do
      assert scoped_get(fx, "scoped_item").status == 200
      :ok = W.set_grant!(fx, :none)

      for name <- @queryable do
        assert W.norm(scoped_get(fx, name)) == absent(fx), name
      end
    end

    test "a type TypeAccess hides, and the nonexistent name itself", %{fx: fx} do
      :ok = restrict!(fx.schema_name, "scoped_item")

      assert {404, _headers, _body} = absent(fx)
      assert W.norm(scoped_get(fx, "scoped_item")) == absent(fx)
      assert W.norm(scoped_get(fx, "another_ghost")) == absent(fx)
    end

    test "a principal without the coarse permission keeps the uniform 403", %{fx: fx} do
      for role <- ["AGENT_RUNNER", "CANDIDATE"] do
        caller = %{fx | admin_token: Fixture.mint_token!(fx, [role])}
        # by-name is unchanged and gated on the same permission: its 403 is the reference
        reference =
          caller |> W.admin_request(:get, @base <> "/by-name/scoped_item", nil) |> W.norm()

        assert {403, _headers, %{"detail" => "insufficient permissions"}} = reference

        for name <- ["scoped_item", @undeclared, @ghost] do
          assert W.norm(admin_get(caller, name)) == reference, "#{role} #{name}"
        end
      end
    end
  end

  describe "AC 6: query-count parity, before any row read" do
    test "an existing undeclared type runs the statements of a nonexistent name", %{fx: fx} do
      _warm_up = scoped_get(fx, @ghost)

      {existing, existing_sql} = W.statements(fn -> scoped_get(fx, @undeclared) end)
      {missing, missing_sql} = W.statements(fn -> scoped_get(fx, @ghost) end)

      assert existing.status == 404
      assert missing.status == 404
      assert existing_sql == missing_sql

      refute Enum.any?(existing_sql, &(&1 =~ "entity_definitions")),
             "the definition row is not read"
    end
  end

  describe "AC 7: off, shadow and tenant-wide holders are unchanged" do
    test "off and shadow answer an undeclared type 200 and run no shaping read", %{fx: fx} do
      for mode <- [:off, :shadow] do
        :ok = ScopeEnforcementFixture.set_stored_mode!(fx.tenant_id, mode)
        ref = attach_would_deny!()

        {conn, sql} = W.statements(fn -> scoped_get(fx, @undeclared) end)

        assert conn.status == 200, "#{mode}"
        refute Enum.any?(sql, &(&1 =~ "entity_scope_declarations")), "#{mode}"
        refute_received {:would_deny, ^ref}
      end
    end

    test "under on a tenant-wide holder answers an undeclared type 200 with no shaping read",
         %{fx: fx} do
      {conn, sql} = W.statements(fn -> admin_get(fx, @undeclared) end)

      assert conn.status == 200
      refute Enum.any?(sql, &(&1 =~ "entity_scope_declarations"))

      :ok = W.set_grant!(fx, :tenant_wide)
      assert scoped_get(fx, @undeclared).status == 200
    end
  end

  describe "AC 8: cross-tenant" do
    test "another tenant's definition name answers as a nonexistent one", %{fx: fx} do
      other = S.tenant!("impl526a-b")
      {:ok, _seeded} = Letflow.Entities.EventTypes.seed!(other.schema_name)
      active!(other.schema_name, "only_in_b")

      assert W.norm(scoped_get(fx, "only_in_b")) == absent(fx)

      admin_ghost = fx |> admin_get(@ghost) |> W.norm()
      assert W.norm(admin_get(fx, "only_in_b")) == admin_ghost
    end
  end

  describe "AC 12: a column declaration the compiler cannot apply is not queryable" do
    test "the type table is gone (:latest source)", %{fx: fx} do
      assert scoped_get(fx, "scoped_item").status == 200
      :ok = F.drop_type_table!(fx, "scoped_item")

      assert admin_get(fx, "scoped_item").status == 200
      assert W.norm(scoped_get(fx, "scoped_item")) == absent(fx)
    end

    test "the declared column is not on the table", %{fx: fx} do
      assert scoped_get(fx, "scoped_item").status == 200
      :ok = F.drop_scope_column!(fx, "scoped_item")

      assert admin_get(fx, "scoped_item").status == 200
      assert W.norm(scoped_get(fx, "scoped_item")) == absent(fx)
    end
  end

  describe "the other three definition reads stay :tenant_wide" do
    test "a scoped holder still gets the uniform 403 on by-name, :id and the list", %{fx: fx} do
      id = W.json(admin_get(fx, "scoped_item"))["id"]

      for url <- [@base <> "/by-name/scoped_item", @base <> "/" <> id, @base] do
        conn = W.request(fx, :get, url, nil)
        assert conn.status == 403, url
        assert W.json(conn)["detail"] == "insufficient permissions", url
      end
    end
  end

  defp attach_would_deny! do
    ref = make_ref()
    id = {__MODULE__, ref}

    :ok =
      :telemetry.attach(
        id,
        [:letflow, :scope, :shadow, :would_deny],
        &__MODULE__.handle_would_deny/4,
        {self(), ref}
      )

    on_exit(fn -> :telemetry.detach(id) end)
    ref
  end

  @doc false
  def handle_would_deny(_event, _measurements, _metadata, {pid, ref}),
    do: send(pid, {:would_deny, ref})
end

defmodule Letflow.Identity.RoleBackfillNamedRolesTest do
  @moduledoc """
  REQ-967 criteria 1 and 3: `Letflow.Identity.RoleRegistry.bind_platform_roles/2`
  (lib/letflow/identity/role_registry.ex) binds a NAMED list of platform roles for one tenant, and
  `Letflow.Identity.RoleBackfill.bind_roles/2` (lib/letflow/identity/role_backfill.ex) does it
  with the re-sync reset of the tenant's users. Real Postgres, real tenant schemas.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query

  alias Letflow.Audit.Entry
  alias Letflow.Identity
  alias Letflow.Identity.Group
  alias Letflow.Identity.GroupMember
  alias Letflow.Identity.RoleBackfill
  alias Letflow.Identity.RoleRegistry
  alias Letflow.Identity.TenantRole
  alias Letflow.Identity.User
  alias Letflow.Oidc.IdentityContext
  alias Letflow.TenantFixture

  @plant ~w(MES_QA_RELEASER MES_OPERATOR MES_SHIFT_LEAD MES_QC_ANALYST)

  defp tenant!(prefix) do
    %{schema_name: schema} =
      TenantFixture.provisioned_tenant!(slug_prefix: prefix, display_name: "REQ-967 #{prefix}")

    schema
  end

  defp user!(schema) do
    n = System.unique_integer([:positive])

    %User{}
    |> Ecto.Changeset.change(%{
      username: "req967-#{n}",
      display_name: "REQ-967 #{n}",
      email: "req967-#{n}@example.com",
      password_hash: "__NO_PASSWORD_SET__",
      status: :active,
      auth_source: :internal
    })
    |> Repo.insert!(prefix: schema)
  end

  defp synced!(schema) do
    schema
    |> user!()
    |> Ecto.Changeset.change(role_claims_synced_at: DateTime.utc_now())
    |> Repo.update!(prefix: schema)
  end

  defp marker(schema, user), do: Repo.get!(User, user.id, prefix: schema).role_claims_synced_at

  defp rows(schema) do
    %{
      roles:
        Repo.all(from(t in TenantRole, order_by: t.name, select: {t.name, t.kind, t.group_id}),
          prefix: schema
        ),
      groups:
        Repo.all(from(g in Group, order_by: g.name, select: {g.name, g.id}), prefix: schema),
      members:
        Repo.all(
          from(m in GroupMember,
            order_by: [m.group_id, m.user_id],
            select: {m.group_id, m.user_id}
          ),
          prefix: schema
        ),
      markers:
        Repo.all(from(u in User, order_by: u.id, select: {u.id, u.role_claims_synced_at}),
          prefix: schema
        ),
      audit: Repo.aggregate(Entry, :count, prefix: schema)
    }
  end

  defp entries(schema, action),
    do: Repo.all(from(e in Entry, where: e.action == ^action), prefix: schema)

  defp role(schema, name), do: Repo.get_by(TenantRole, [name: name], prefix: schema)

  defp group!(schema, name) do
    {:ok, group} = RoleRegistry.get_or_create_group_by_name(name, prefix: schema)
    group
  end

  defp context(actor_id), do: %{actor_id: actor_id, trace_id: "req967-trace", source: "test"}

  describe "bind_platform_roles/2 (criterion 1)" do
    test "binds exactly the named roles, each to the group named after it, and a second call changes nothing" do
      schema = tenant!("req967-bind")
      user = synced!(schema)

      assert {:ok, %{roles: roles, skipped_enforced: []}} =
               RoleRegistry.bind_platform_roles(@plant, prefix: schema)

      assert Enum.map(roles, & &1.name) == @plant

      assert %{roles: bound, groups: groups} = before = rows(schema)
      assert Enum.map(bound, &elem(&1, 0)) == Enum.sort(@plant)
      assert Enum.map(groups, &elem(&1, 0)) == Enum.sort(@plant)

      for {name, kind, group_id} <- bound do
        assert kind == :platform_role
        assert {name, group_id} in groups
      end

      # The binding function itself leaves the sync markers alone.
      assert %DateTime{} = marker(schema, user)

      assert {:ok, _} = RoleRegistry.bind_platform_roles(@plant, prefix: schema)
      assert rows(schema) == before
    end

    test "an existing platform-role binding is never moved" do
      schema = tenant!("req967-keep")
      custom = group!(schema, "plant-releasers")

      {:ok, _} =
        RoleRegistry.upsert_role("MES_QA_RELEASER", :platform_role, custom.id, prefix: schema)

      assert {:ok, _} = RoleRegistry.bind_platform_roles(@plant, prefix: schema)
      assert role(schema, "MES_QA_RELEASER").group_id == custom.id
    end

    test "a routing role holding a named role's name fails closed and writes nothing" do
      schema = tenant!("req967-routing")
      group = group!(schema, "routing")

      {:ok, _} =
        RoleRegistry.upsert_role("MES_QC_ANALYST", :process_routing_role, group.id,
          prefix: schema
        )

      before = rows(schema)

      assert {:error, {:role_name_taken_by_routing_role, "MES_QC_ANALYST"}} =
               RoleRegistry.bind_platform_roles(@plant, prefix: schema)

      assert {:error, {:role_name_taken_by_routing_role, "MES_QC_ANALYST"}} =
               RoleBackfill.bind_roles(@plant, prefix: schema)

      assert rows(schema) == before
    end

    test "a name outside the platform role set, and PLATFORM_ADMIN in a tenant, are refused before any write" do
      schema = tenant!("req967-refuse")
      synced!(schema)
      before = rows(schema)

      for {extra, reason} <- [
            {"MES_PLANT_BOSS", :name_not_a_recognized_platform_role},
            {"PLATFORM_ADMIN", :platform_admin_outside_platform_tenant}
          ] do
        assert {:error, ^reason} =
                 RoleRegistry.bind_platform_roles(@plant ++ [extra], prefix: schema)

        assert {:error, ^reason} = RoleBackfill.bind_roles(@plant ++ [extra], prefix: schema)
      end

      assert rows(schema) == before
    end

    test "a binding over a group with members is audited as role_binding.created with the actor" do
      schema = tenant!("req967-audit")
      user = user!(schema)
      actor = Ecto.UUID.generate()
      group = group!(schema, "MES_QA_RELEASER")
      {:ok, _} = Identity.add_group_member(group.id, user.id, prefix: schema)

      assert {:ok, _} =
               RoleRegistry.bind_platform_roles(@plant,
                 prefix: schema,
                 audit_context: context(actor)
               )

      assert [entry] = entries(schema, "role_binding.created")
      assert entry.actor_id == actor
      assert entry.after_state["name"] == "MES_QA_RELEASER"
      assert entry.after_state["granted_user_ids"] == [user.id]
    end
  end

  describe "RoleBackfill.bind_roles/2 (criterion 3)" do
    test "binds the roles, clears the tenant's sync markers and audits the reset; a second call changes nothing" do
      schema = tenant!("req967-reset")
      user = synced!(schema)
      actor = Ecto.UUID.generate()

      assert {:ok, %{bound: @plant, markers_reset: 1, skipped_enforced: []}} =
               RoleBackfill.bind_roles(@plant, prefix: schema, audit_context: context(actor))

      assert marker(schema, user) == nil
      assert [reset] = entries(schema, "role_claims_sync.reset")
      assert reset.actor_id == actor
      assert reset.trace_id == "req967-trace"
      assert reset.after_state["reset_user_ids"] == [user.id]
      assert reset.after_state["source"] == "role_backfill"

      # The user logs in again and is synced; the second call must leave that marker alone.
      User
      |> Repo.get!(user.id, prefix: schema)
      |> Ecto.Changeset.change(role_claims_synced_at: DateTime.utc_now())
      |> Repo.update!(prefix: schema)

      before = rows(schema)

      assert {:ok, %{bound: [], markers_reset: 0}} =
               RoleBackfill.bind_roles(@plant, prefix: schema)

      assert rows(schema) == before
    end

    test "a revocation in force is honoured at the next sync" do
      schema = tenant!("req967-revoked")
      user = synced!(schema)
      admin = user!(schema)

      assert {:ok, _} = RoleBackfill.bind_roles(["MES_OPERATOR"], prefix: schema)
      operators = role(schema, "MES_OPERATOR").group_id
      {:ok, _} = Identity.add_group_member(operators, user.id, prefix: schema)
      {:ok, _} = Identity.add_group_member(operators, admin.id, prefix: schema)
      :ok = Identity.remove_group_member(operators, user.id, prefix: schema)

      assert {:ok, %{bound: ["MES_QA_RELEASER"]}} =
               RoleBackfill.bind_roles(["MES_OPERATOR", "MES_QA_RELEASER"], prefix: schema)

      assert marker(schema, user) == nil

      synced =
        Identity.sync_role_claims_from_token(
          Repo.get!(User, user.id, prefix: schema),
          %IdentityContext{
            external_user_id: "sub-req967",
            tenant_id: "unused",
            realm: "unused",
            roles: ["MES_OPERATOR", "MES_QA_RELEASER"],
            email: user.email,
            preferred_username: user.username,
            display_name: user.display_name
          },
          prefix: schema
        )

      assert %DateTime{} = synced.role_claims_synced_at

      assert Identity.list_effective_role_names(user.id, prefix: schema) == ["MES_QA_RELEASER"]
    end

    test "the other tenant keeps its groups, bindings, memberships and markers" do
      mine = tenant!("req967-mine")
      other = tenant!("req967-other")
      synced!(other)
      before = rows(other)

      assert {:ok, _} = RoleBackfill.bind_roles(@plant, prefix: mine)

      assert rows(other) == before
    end

    test "a prefix that is not a tenant schema is refused" do
      assert {:error, :invalid_schema_name} =
               RoleBackfill.bind_roles(@plant, prefix: "public")
    end
  end
end

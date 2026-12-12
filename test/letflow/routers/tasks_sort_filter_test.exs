defmodule Letflow.Routers.TasksSortFilterTest do
  @moduledoc """
  T-4480 (owner report SR-13): `GET /tasks` and `GET /tasks/inbox` take `status`, `sort` (+ `dir`
  or a `-` prefix) and the scope view `filter` (me | group | all), applied over the WHOLE list, and
  return `process_code`, `issuer_id` and `issuer_name` next to the existing columns. Invented
  data only. Dispatches the router directly like `tasks_test.exs`.
  """

  use Letflow.DataCase, async: false
  @moduletag :slow

  import Plug.Test
  import Plug.Conn
  import Ecto.Query, only: [from: 2]

  alias Letflow.Definitions
  alias Letflow.Engine.Task, as: EngineTask
  alias Letflow.Engine.TokenRecord
  alias Letflow.EventStore.InstanceProjection
  alias Letflow.Identity.User
  alias Letflow.TenantFixture

  @opts Letflow.Routers.Tasks.init([])

  setup do
    tenant = TenantFixture.provisioned_tenant!(slug_prefix: "t4480-sort")
    me = insert_user!(tenant, "Mira Me")
    other = insert_user!(tenant, "Olga Other")
    issuer_b = insert_user!(tenant, "Bek Issuer")
    issuer_a = insert_user!(tenant, "Anna Issuer")

    def_a = definition!(tenant, "pc-alpha")
    def_z = definition!(tenant, "pc-zulu")
    def_m = definition!(tenant, "pc-mid")

    now = DateTime.utc_now()

    # t1: oldest, mine (USER me), alpha, issued by Bek, PENDING
    t1 = task!(tenant, def_a, issuer_b, %{assignee_type: "USER", assignee_ref: me.id}, -300, now)
    # t2: open to a role, zulu, issued by Anna, PENDING
    t2 =
      task!(
        tenant,
        def_z,
        issuer_a,
        %{assignee_type: "ROLE", assignee_ref: "approver"},
        -200,
        now
      )

    # t3: someone else's, alpha, issued by Anna, COMPLETED
    t3 =
      task!(tenant, def_m, issuer_a, %{assignee_type: "USER", assignee_ref: other.id}, -100, now)

    set_status!(tenant, t3, :completed)

    %{tenant: tenant, me: me, other: other, t1: t1, t2: t2, t3: t3}
  end

  defp insert_user!(tenant, display_name) do
    %User{}
    |> Ecto.Changeset.change(%{
      username: "u-#{Ecto.UUID.generate()}",
      display_name: display_name,
      email: "u-#{Ecto.UUID.generate()}@example.com",
      password_hash: "__NO_PASSWORD_SET__",
      status: :active,
      auth_source: :internal
    })
    |> Repo.insert!(prefix: tenant.schema_name)
  end

  defp definition!(tenant, name) do
    graph = %{
      "nodes" => [
        %{"id" => "start", "node_type" => "START"},
        %{"id" => "task", "node_type" => "HUMAN_TASK", "attributes" => %{"role" => "approver"}},
        %{"id" => "end", "node_type" => "END"}
      ],
      "edges" => [
        %{"id" => "e1", "source" => "start", "target" => "task"},
        %{"id" => "e2", "source" => "task", "target" => "end"}
      ]
    }

    {:ok, d} =
      Definitions.create(
        %{name: name, version: "1.0.0", graph: graph, created_by: Ecto.UUID.generate()},
        prefix: tenant.schema_name
      )

    {:ok, %{definition: active}} = Definitions.activate(d.id, prefix: tenant.schema_name)
    active
  end

  defp task!(tenant, definition, issuer, attrs, age_seconds, now) do
    instance_id = Ecto.UUID.generate()

    %InstanceProjection{}
    |> InstanceProjection.insert_changeset(%{
      instance_id: instance_id,
      status: :active,
      definition_id: definition.id,
      started_by: issuer.id
    })
    |> Repo.insert!(prefix: tenant.schema_name)

    token =
      %TokenRecord{}
      |> TokenRecord.insert_changeset(%{
        instance_id: instance_id,
        node_id: "task",
        branch_id: "b1"
      })
      |> Repo.insert!(prefix: tenant.schema_name)

    task =
      %EngineTask{}
      |> EngineTask.insert_changeset(
        Map.merge(
          %{instance_id: instance_id, token_id: token.id, node_id: "task", node_name: "Task"},
          attrs
        )
      )
      |> Repo.insert!(prefix: tenant.schema_name)

    at = DateTime.add(now, age_seconds, :second)

    from(t in EngineTask, where: t.id == ^task.id)
    |> Repo.update_all([set: [inserted_at: at]], prefix: tenant.schema_name)

    task
  end

  defp set_status!(tenant, task, status) do
    from(t in EngineTask, where: t.id == ^task.id)
    |> Repo.update_all([set: [status: status]], prefix: tenant.schema_name)
  end

  defp get(tenant, path, user_id, roles \\ ["TENANT_ADMIN"]) do
    conn =
      conn(:get, path)
      |> assign(:auth_context, %{user_id: user_id, tenant_id: tenant.tenant_id, roles: roles})
      |> assign(:trace_id, "fixed-test-trace-id")
      |> then(&Letflow.Routers.Tasks.call(&1, @opts))

    {conn.status, Jason.decode!(conn.resp_body)}
  end

  defp ids(body), do: Enum.map(body["items"], & &1["id"])

  for route <- ["/", "/inbox"] do
    describe "GET #{route}" do
      test "status filter keeps only that status", c do
        {200, body} = get(c.tenant, "#{unquote(route)}?status=COMPLETED", c.me.id)
        assert ids(body) == [c.t3.id]
        {200, body} = get(c.tenant, "#{unquote(route)}?status=PENDING", c.me.id)
        assert Enum.sort(ids(body)) == Enum.sort([c.t1.id, c.t2.id])
        {400, _} = get(c.tenant, "#{unquote(route)}?status=NOPE", c.me.id)
      end

      test "the three scope filters narrow the whole list", c do
        {200, all} = get(c.tenant, "#{unquote(route)}?filter=all", c.me.id)
        assert Enum.sort(ids(all)) == Enum.sort([c.t1.id, c.t2.id, c.t3.id])
        {200, me} = get(c.tenant, "#{unquote(route)}?filter=me", c.me.id)
        assert Enum.sort(ids(me)) == Enum.sort([c.t1.id, c.t2.id])
        {200, group} = get(c.tenant, "#{unquote(route)}?filter=group", c.me.id)
        assert ids(group) == [c.t2.id]
        {400, _} = get(c.tenant, "#{unquote(route)}?filter=bogus", c.me.id)
      end

      test "each sort key, both directions", c do
        expect = %{
          "created_at" => [c.t1.id, c.t2.id, c.t3.id],
          "status" => nil,
          "process_code" => [c.t1.id, c.t3.id, c.t2.id],
          "issuer" => nil,
          "assignee" => nil,
          "instance_id" => nil
        }

        for {key, asc} <- expect do
          {200, up} = get(c.tenant, "#{unquote(route)}?sort=#{key}&dir=asc", c.me.id)
          {200, down} = get(c.tenant, "#{unquote(route)}?sort=#{key}&dir=desc", c.me.id)
          {200, pref} = get(c.tenant, "#{unquote(route)}?sort=-#{key}", c.me.id)
          assert ids(down) == Enum.reverse(ids(up)), key
          assert ids(pref) == ids(down), key
          if asc, do: assert(ids(up) == asc, key)
        end

        {200, st} = get(c.tenant, "#{unquote(route)}?sort=status&dir=asc", c.me.id)
        assert hd(ids(st)) == c.t3.id
        {200, is} = get(c.tenant, "#{unquote(route)}?sort=issuer&dir=desc", c.me.id)
        assert hd(ids(is)) == c.t1.id

        {200, up} = get(c.tenant, "#{unquote(route)}?sort=instance_id&dir=asc", c.me.id)
        instance_ids = Enum.map(up["items"], & &1["instance_id"])
        assert instance_ids == Enum.sort(instance_ids)
      end

      test "a bad sort or dir answers 400", c do
        {400, _} = get(c.tenant, "#{unquote(route)}?sort=password", c.me.id)
        {400, _} = get(c.tenant, "#{unquote(route)}?sort=status&dir=sideways", c.me.id)
      end

      test "pagination keeps working with a sort, no overlap or gap", c do
        {200, p1} = get(c.tenant, "#{unquote(route)}?sort=process_code&page_size=2", c.me.id)
        assert length(p1["items"]) == 2 and is_binary(p1["next_cursor"])

        cursor = URI.encode_www_form(p1["next_cursor"])

        {200, p2} =
          get(
            c.tenant,
            "#{unquote(route)}?sort=process_code&page_size=2&cursor=#{cursor}",
            c.me.id
          )

        assert p2["next_cursor"] == nil
        assert ids(p1) ++ ids(p2) == [c.t1.id, c.t3.id, c.t2.id]
      end

      test "a sorted cursor is refused without that sort, and the reverse", c do
        {200, p1} = get(c.tenant, "#{unquote(route)}?sort=issuer&page_size=1", c.me.id)
        cursor = URI.encode_www_form(p1["next_cursor"])
        {422, _} = get(c.tenant, "#{unquote(route)}?page_size=1&cursor=#{cursor}", c.me.id)

        {200, d1} = get(c.tenant, "#{unquote(route)}?page_size=1", c.me.id)
        dcursor = URI.encode_www_form(d1["next_cursor"])

        {422, _} =
          get(c.tenant, "#{unquote(route)}?sort=issuer&page_size=1&cursor=#{dcursor}", c.me.id)
      end

      test "rows carry process code, issuer and assignee columns", c do
        {200, body} = get(c.tenant, "#{unquote(route)}?sort=created_at", c.me.id)
        [first | _] = body["items"]
        assert first["id"] == c.t1.id
        assert first["process_code"] == "pc-alpha"
        assert first["issuer_name"] == "Bek Issuer"
        assert first["assignee_name"] == "Mira Me"
        assert is_binary(first["created_at"]) and first["created_at"] =~ "T"
        assert first["status"] == "PENDING"
      end
    end
  end
end

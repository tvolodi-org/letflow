defmodule Letflow.Routers.ClaimedTaskAndAttachmentParticipationTest do
  @moduledoc """
  T-5446 (audit T-5436): the attacker's requests through `Letflow.Router`.

    * `lib/letflow/tasks.ex`: a claim rewrites a routed task to `USER`, and a process operator
      without the routing role could then reassign it to themselves and complete it. The reassign
      rule now follows the pinned node (a route stage: the current stage), and assign/reassign
      audit rows name the actor.
    * `lib/letflow/routers/instances.ex`: a task worker could list, download, upload, delete and
      link the attachments of an instance it takes no part in.
  """

  use Letflow.DataCase, async: false

  import Plug.Test
  import Plug.Conn
  import Ecto.Query

  alias Letflow.Approval.Route
  alias Letflow.Audit.Entry
  alias Letflow.Definitions
  alias Letflow.Engine
  alias Letflow.Engine.Task, as: EngineTask
  alias Letflow.Identity
  alias Letflow.Identity.Group
  alias Letflow.Identity.GroupMember
  alias Letflow.Identity.TenantRole
  alias Letflow.Identity.User
  alias Letflow.Repository.Attachment
  alias Letflow.Repository.Attachments
  alias Letflow.TenantFixture

  @boundary "t5446b"

  defp insert_user!(prefix) do
    %User{}
    |> Ecto.Changeset.change(%{
      username: "t5446-#{Ecto.UUID.generate()}",
      display_name: "T5446 User",
      email: "t5446-#{Ecto.UUID.generate()}@example.com",
      password_hash: "__NO_PASSWORD_SET__",
      status: :active,
      auth_source: :internal
    })
    |> Repo.insert!(prefix: prefix)
  end

  defp group!(prefix, members) do
    group =
      Repo.insert!(%Group{name: "g-#{System.unique_integer([:positive])}"}, prefix: prefix)

    for user <- members do
      Repo.insert!(%GroupMember{group_id: group.id, user_id: user.id}, prefix: prefix)
    end

    group
  end

  defp role!(prefix, name, members) do
    group = group!(prefix, members)

    Repo.insert!(%TenantRole{name: name, group_id: group.id, kind: :process_routing_role},
      prefix: prefix
    )
  end

  defp token!(user, prefix, role) do
    {:ok, %{plaintext: plaintext}} =
      Identity.create_token(user.id, %{roles: [role], expires_at: nil}, prefix: prefix)

    plaintext
  end

  defp ctx! do
    tenant =
      TenantFixture.provisioned_tenant!(
        slug_prefix: "t5446",
        display_name: "T5446 Participation Tenant"
      )

    prefix = tenant.schema_name

    users =
      Map.new(
        [:starter, :holder, :colleague, :outsider, :operator, :admin],
        &{&1, insert_user!(prefix)}
      )

    role!(prefix, "approver", [users.holder, users.colleague])

    roles = %{
      starter: "TASK_WORKER",
      holder: "TASK_WORKER",
      colleague: "PROCESS_OPERATOR",
      outsider: "TASK_WORKER",
      operator: "PROCESS_OPERATOR",
      admin: "TENANT_ADMIN"
    }

    %{
      prefix: prefix,
      tenant_id: tenant.tenant.id,
      slug: tenant.tenant.slug,
      users: users,
      tokens: Map.new(roles, fn {who, role} -> {who, token!(users[who], prefix, role)} end)
    }
  end

  # One running instance whose only HUMAN_TASK carries `attributes`; returns `{instance_id, task}`.
  defp start!(ctx, attributes) do
    {:ok, definition} =
      Definitions.create(
        %{
          name: "t5446-def-#{System.unique_integer([:positive])}",
          version: "1.0.0",
          graph: %{
            "nodes" => [
              %{"id" => "start", "node_type" => "START"},
              %{"id" => "task", "node_type" => "HUMAN_TASK", "attributes" => attributes},
              %{"id" => "end", "node_type" => "END"}
            ],
            "edges" => [
              %{"id" => "e1", "source" => "start", "target" => "task"},
              %{"id" => "e2", "source" => "task", "target" => "end"}
            ]
          },
          created_by: Ecto.UUID.generate()
        },
        prefix: ctx.prefix
      )

    {:ok, %{definition: activated}} = Definitions.activate(definition.id, prefix: ctx.prefix)

    {:ok, result} =
      Engine.create(
        %{
          definition_id: activated.id,
          initial_variables: %{},
          actor_id: ctx.users.starter.id,
          idempotency_key: "start-#{System.unique_integer([:positive])}"
        },
        prefix: ctx.prefix
      )

    task =
      Repo.one!(from(t in EngineTask, where: t.instance_id == ^result.instance_id),
        prefix: ctx.prefix
      )

    {result.instance_id, task}
  end

  defp request(ctx, who, method, path, body \\ nil, content_type \\ "application/json") do
    conn =
      if body, do: conn(method, path, body), else: conn(method, path)

    conn =
      if body, do: put_req_header(conn, "content-type", content_type), else: conn

    conn
    |> put_req_header("authorization", "Bearer " <> Map.fetch!(ctx.tokens, who))
    |> put_req_header("x-tenant-slug", ctx.slug)
    |> put_req_header("idempotency-key", "k-#{System.unique_integer([:positive])}")
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp claim!(ctx, who, task) do
    resp = request(ctx, who, :post, "/api/v1/tasks/#{task.id}/claim")
    assert resp.status == 200
  end

  defp reassign(ctx, who, task, target) do
    body = Jason.encode!(%{"user_id" => ctx.users[target].id})
    request(ctx, who, :post, "/api/v1/tasks/#{task.id}/reassign", body)
  end

  defp row(ctx, task), do: Repo.get!(EngineTask, task.id, prefix: ctx.prefix)

  defp audit_rows(ctx, task, action) do
    Repo.all(from(e in Entry, where: e.action == ^action and e.resource_id == ^task.id),
      prefix: ctx.prefix
    )
  end

  # The operator takes a task `holder` has claimed: refused, the task stays, completion refused.
  defp assert_takeover_refused(ctx, task, status) do
    resp = reassign(ctx, :operator, task, :operator)
    assert resp.status == status

    assert row(ctx, task).assignee_ref == ctx.users.holder.id
    assert audit_rows(ctx, task, "task.reassign") == []

    done =
      request(ctx, :operator, :post, "/api/v1/tasks/#{task.id}/complete", Jason.encode!(%{}))

    assert done.status in [403, 404, 409]
    assert row(ctx, task).status == :pending
  end

  describe "a claimed routed task keeps the routing rule" do
    test "ROLE: an operator without the role cannot take the claimed task" do
      ctx = ctx!()
      {_instance, task} = start!(ctx, %{"role" => "approver"})
      claim!(ctx, :holder, task)

      assert_takeover_refused(ctx, task, 409)
    end

    test "GROUP: a non-member operator cannot take the claimed task" do
      ctx = ctx!()
      group = group!(ctx.prefix, [ctx.users.holder])
      {_instance, task} = start!(ctx, %{"role" => group.id, "assignee_type" => "GROUP"})
      claim!(ctx, :holder, task)

      assert_takeover_refused(ctx, task, 409)
    end

    test "STARTER: an operator who is neither starter nor role holder gets the missing-task 404" do
      ctx = ctx!()
      {_instance, task} = start!(ctx, %{"role" => "approver", "assignee_type" => "STARTER"})
      claim!(ctx, :holder, task)

      assert_takeover_refused(ctx, task, 404)
    end

    test "approval route stage: the current stage's role decides, not the node's role" do
      ctx = ctx!()
      role!(ctx.prefix, "node-role", [ctx.users.operator])

      Repo.insert!(
        %Route{
          tenant_id: ctx.tenant_id,
          module_id: "stock",
          reason: "test route",
          changed_by: ctx.users.admin.id,
          stages: [%{"who" => %{"role" => "approver"}, "how_many" => 1}]
        },
        prefix: ctx.prefix
      )

      {_instance, task} = start!(ctx, %{"role" => "node-role", "approval_route" => "stock"})
      assert task.assignee_ref == "approver"
      claim!(ctx, :holder, task)

      assert_takeover_refused(ctx, task, 409)
    end

    test "a holder of the role and a tenant admin may still reassign it, and are recorded" do
      ctx = ctx!()

      for actor <- [:colleague, :admin] do
        {_instance, task} = start!(ctx, %{"role" => "approver"})
        claim!(ctx, :holder, task)

        assert reassign(ctx, actor, task, :operator).status == 200
        assert [entry] = audit_rows(ctx, task, "task.reassign")
        assert entry.actor_id == ctx.users[actor].id
      end
    end

    test "a task addressed to a person by its node is reassigned as before" do
      ctx = ctx!()

      {_instance, task} =
        start!(ctx, %{"role" => ctx.users.holder.id, "assignee_type" => "USER"})

      assert reassign(ctx, :operator, task, :operator).status == 200
    end

    test "assign records the actor" do
      ctx = ctx!()
      {_instance, task} = start!(ctx, %{"role" => "approver"})

      task
      |> Ecto.Changeset.change(%{assignee_type: nil, assignee_ref: nil})
      |> Repo.update!(prefix: ctx.prefix)

      body = Jason.encode!(%{"user_id" => ctx.users.holder.id})
      resp = request(ctx, :operator, :post, "/api/v1/tasks/#{task.id}/assign", body)
      assert resp.status == 200
      assert [entry] = audit_rows(ctx, task, "task.assign")
      assert entry.actor_id == ctx.users.operator.id
    end
  end

  # ── attachments ──────────────────────────────────────────────────────

  defp attach!(ctx, instance_id) do
    {:ok, attachment} =
      Attachments.upload(
        %{
          instance_id: instance_id,
          raw_bytes: "salary 9000",
          file_name: "secret.txt",
          content_type: "text/plain",
          uploaded_by: ctx.users.starter.id,
          description: nil
        },
        prefix: ctx.prefix
      )

    attachment
  end

  defp multipart do
    "--#{@boundary}\r\n" <>
      "content-disposition: form-data; name=\"file\"; filename=\"planted.txt\"\r\n" <>
      "content-type: text/plain\r\n\r\nplanted\r\n--#{@boundary}--\r\n"
  end

  defp attachment_requests(ctx, who, instance_id, attachment_id) do
    base = "/api/v1/instances/#{instance_id}/attachments"

    %{
      list: request(ctx, who, :get, base),
      content: request(ctx, who, :get, "#{base}/#{attachment_id}"),
      upload:
        request(ctx, who, :post, base, multipart(), "multipart/form-data; boundary=#{@boundary}"),
      link: request(ctx, who, :post, "#{base}/#{attachment_id}/link"),
      delete: request(ctx, who, :delete, "#{base}/#{attachment_id}")
    }
  end

  defp attachment_count(ctx, instance_id) do
    Repo.aggregate(from(a in Attachment, where: a.instance_id == ^instance_id), :count,
      prefix: ctx.prefix
    )
  end

  describe "attachments of an instance the task worker takes no part in" do
    test "list, download, upload, link and delete are refused like a missing instance" do
      ctx = ctx!()
      {instance_id, _task} = start!(ctx, %{"role" => "approver"})
      attachment = attach!(ctx, instance_id)

      responses = attachment_requests(ctx, :outsider, instance_id, attachment.id)

      # Upload and delete need :AttachmentsManage; a 403 there is as good a refusal as the 404.
      assert responses.list.status == 404
      assert responses.content.status == 404

      for {name, resp} <- responses do
        assert {name, resp.status in [403, 404]} == {name, true}
        refute resp.resp_body =~ "salary 9000"
        refute resp.resp_body =~ "secret.txt"
      end

      assert attachment_count(ctx, instance_id) == 1
    end

    test "a signed link is not served to an uninvolved task worker" do
      ctx = ctx!()
      {instance_id, _task} = start!(ctx, %{"role" => "approver"})
      attachment = attach!(ctx, instance_id)
      path = "/api/v1/instances/#{instance_id}/attachments/#{attachment.id}"

      issued = request(ctx, :admin, :post, path <> "/link")
      assert issued.status == 200
      %{"token" => token} = Jason.decode!(issued.resp_body)

      resp =
        request(
          ctx,
          :outsider,
          :get,
          path <> "/link-content?link_token=" <> URI.encode_www_form(token)
        )

      assert resp.status == 404
      refute resp.resp_body =~ "salary 9000"
    end

    test "the starter and a holder of the task's role still read them" do
      ctx = ctx!()
      {instance_id, _task} = start!(ctx, %{"role" => "approver"})
      attachment = attach!(ctx, instance_id)
      path = "/api/v1/instances/#{instance_id}/attachments/#{attachment.id}"

      for who <- [:starter, :holder, :operator] do
        resp = request(ctx, who, :get, path)
        assert {who, resp.status} == {who, 200}
      end
    end
  end
end

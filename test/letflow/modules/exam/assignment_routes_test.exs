defmodule Letflow.Modules.Exam.AssignmentRoutesTest do
  @moduledoc """
  T-3788 (BP-EXAM-02, last task): `POST/GET /assignments` and `DELETE /assignments/:record_id` of
  the exam module, gated by `:ExamAuthoringWrite` (TENANT_ADMIN). Full pipeline dispatch.
  """

  use Letflow.DataCase, async: false

  import Plug.Test
  import Plug.Conn

  alias Letflow.Entities.Record.Latest
  alias Letflow.ExamFixtures
  alias Letflow.Identity
  alias Letflow.Identity.Tenant
  alias Letflow.Identity.User
  alias Letflow.Modules.Exam.Session

  @base "/api/v1/modules/exam/assignments"

  defp dispatch(conn), do: Letflow.Router.call(conn, Letflow.Router.init([]))

  defp request(method, path, ctx, body \\ nil) do
    conn =
      case body do
        nil ->
          conn(method, path)

        body ->
          conn(method, path, Jason.encode!(body))
          |> put_req_header("content-type", "application/json")
      end

    conn
    |> put_req_header("authorization", "Bearer " <> ctx.plaintext)
    |> put_req_header("x-tenant-slug", ctx.slug)
    |> put_req_header("x-trace-id", "t-3788")
    |> dispatch()
  end

  defp json(conn), do: Jason.decode!(conn.resp_body)

  defp user_ctx(tenant, roles) do
    user =
      %User{}
      |> Ecto.Changeset.change(%{
        username: "t3788-#{Ecto.UUID.generate()}",
        display_name: "T-3788 test user",
        email: "t3788-#{Ecto.UUID.generate()}@example.com",
        password_hash: "__NO_PASSWORD_SET__",
        status: :active,
        auth_source: :internal
      })
      |> Repo.insert!(prefix: tenant.schema_name)

    {:ok, %{plaintext: plaintext}} =
      Identity.create_token(user.id, %{roles: roles, expires_at: nil}, prefix: tenant.schema_name)

    %{schema_name: tenant.schema_name, slug: tenant.slug, plaintext: plaintext, user_id: user.id}
  end

  setup do
    %{tenant_id: tenant_id, schema_name: schema} =
      ExamFixtures.provisioned_tenant_with_exam_definitions("t3788")

    ExamFixtures.activate_remaining_authoring_definitions!(schema)
    :ok = ExamFixtures.ensure_assignment_definition_active!(schema)
    %Tenant{slug: slug} = Repo.get(Tenant, tenant_id)
    tenant = %{schema_name: schema, slug: slug}

    admin = user_ctx(tenant, ["TENANT_ADMIN"])
    candidate = user_ctx(tenant, ["CANDIDATE"])

    exam =
      request("POST", "/api/v1/modules/exam/authoring/exam", admin, %{
        "field_values" => %{
          "title" => %{"en" => "Exam"},
          "status" => "draft",
          "time_limit_minutes" => 30,
          "passing_score_pct" => 60.0,
          "max_attempts" => 3,
          "shuffle_questions" => false,
          "shuffle_options" => false,
          "show_answers" => "never",
          "on_tab_switch" => "log",
          "certificate_enabled" => false
        }
      })

    assert exam.status == 201, exam.resp_body

    {:ok, admin: admin, candidate: candidate, schema: schema, exam_id: json(exam)["record_id"]}
  end

  defp assign(ctx, body), do: request("POST", @base, ctx, body)

  test "A1 assign to a user: 201, assigned_by is the caller, active true; list shows it", c do
    conn =
      assign(c.admin, %{
        "exam_id" => c.exam_id,
        "assignee_type" => "user",
        "assignee_id" => c.candidate.user_id,
        "deadline" => "2027-01-01T10:00:00Z"
      })

    assert conn.status == 201, conn.resp_body
    fv = json(conn)["field_values"]
    assert fv["assigned_by"] == c.admin.user_id
    assert fv["active"] == true
    assert fv["assignee_id"] == c.candidate.user_id

    list = request("GET", @base <> "?exam_id=#{c.exam_id}", c.admin)
    assert list.status == 200
    assert %{"items" => [item], "truncated" => false} = json(list)
    assert item["record_id"] == json(conn)["record_id"]
  end

  test "A2 an assigned candidate passes Session.check_assigned (start no longer :not_assigned)",
       c do
    assert assign(c.admin, %{
             "exam_id" => c.exam_id,
             "assignee_type" => "user",
             "assignee_id" => c.candidate.user_id
           }).status == 201

    other = Ecto.UUID.generate()

    assert {:error, reason} = Session.create(other, c.exam_id, c.schema)
    assert reason == :not_assigned

    assert {:error, reason2} = Session.create(c.candidate.user_id, c.exam_id, c.schema)
    refute reason2 == :not_assigned
  end

  test "A3 withdraw sets active false and keeps the record; twice is a 200 no-op", c do
    id =
      assign(c.admin, %{"exam_id" => c.exam_id, "assignee_type" => "all"})
      |> json()
      |> Map.fetch!("record_id")

    del = request("DELETE", "#{@base}/#{id}", c.admin)
    assert del.status == 200, del.resp_body
    assert json(del)["field_values"]["active"] == false

    {:ok, row} = Latest.get(id, "exam_assignment", c.schema)
    refute row.deleted
    assert row.field_values["active"] == false

    assert request("DELETE", "#{@base}/#{id}", c.admin).status == 200

    assert {:error, :not_assigned} =
             Session.create(c.candidate.user_id, c.exam_id, c.schema)
  end

  test "A4 an active twin is 409; after withdraw the same assignment is allowed again", c do
    body = %{"exam_id" => c.exam_id, "assignee_type" => "all"}
    id = assign(c.admin, body) |> json() |> Map.fetch!("record_id")
    assert assign(c.admin, body).status == 409
    assert request("DELETE", "#{@base}/#{id}", c.admin).status == 200
    assert assign(c.admin, body).status == 201
  end

  test "A5 input refusals: unknown exam 404, bad type/ids/deadline 422, non-object 400", c do
    assert assign(c.admin, %{"exam_id" => Ecto.UUID.generate(), "assignee_type" => "all"}).status ==
             404

    for bad <- [
          %{"exam_id" => c.exam_id, "assignee_type" => "department"},
          %{"exam_id" => c.exam_id, "assignee_type" => "user"},
          %{
            "exam_id" => c.exam_id,
            "assignee_type" => "all",
            "assignee_id" => Ecto.UUID.generate()
          },
          %{"exam_id" => c.exam_id, "assignee_type" => "user", "assignee_id" => "nope"},
          %{
            "exam_id" => c.exam_id,
            "assignee_type" => "all",
            "deadline" => "2027-01-01T10:00:00"
          },
          %{"exam_id" => "nope", "assignee_type" => "all"}
        ] do
      assert assign(c.admin, bad).status == 422, inspect(bad)
    end

    assert assign(c.admin, [1]).status in [400, 422]
    assert request("GET", @base, c.admin).status == 400
    assert request("DELETE", "#{@base}/not-a-uuid", c.admin).status == 404
    assert request("DELETE", "#{@base}/#{Ecto.UUID.generate()}", c.admin).status == 404
  end

  test "A6 assigned_by and active in the body are ignored (not trusted)", c do
    conn =
      assign(c.admin, %{
        "exam_id" => c.exam_id,
        "assignee_type" => "all",
        "assigned_by" => Ecto.UUID.generate(),
        "active" => false
      })

    assert conn.status == 201
    fv = json(conn)["field_values"]
    assert fv["assigned_by"] == c.admin.user_id
    assert fv["active"] == true
  end

  test "A7 a candidate is refused on all three routes and nothing is written", c do
    assert assign(c.candidate, %{"exam_id" => c.exam_id, "assignee_type" => "all"}).status == 403
    assert request("GET", @base <> "?exam_id=#{c.exam_id}", c.candidate).status == 403
    assert request("DELETE", "#{@base}/#{Ecto.UUID.generate()}", c.candidate).status == 403

    list = request("GET", @base <> "?exam_id=#{c.exam_id}", c.admin)
    assert json(list)["items"] == []
  end

  test "A8 another tenant's admin cannot see or withdraw this tenant's assignment", c do
    id =
      assign(c.admin, %{"exam_id" => c.exam_id, "assignee_type" => "all"})
      |> json()
      |> Map.fetch!("record_id")

    %{tenant_id: t2, schema_name: s2} =
      ExamFixtures.provisioned_tenant_with_exam_definitions("t3788b")

    :ok = ExamFixtures.ensure_assignment_definition_active!(s2)
    %Tenant{slug: slug2} = Repo.get(Tenant, t2)
    other = user_ctx(%{schema_name: s2, slug: slug2}, ["TENANT_ADMIN"])

    assert request("DELETE", "#{@base}/#{id}", other).status == 404
    list = request("GET", @base <> "?exam_id=#{c.exam_id}", other)
    assert json(list)["items"] == []
    {:ok, row} = Latest.get(id, "exam_assignment", c.schema)
    assert row.field_values["active"] == true
  end
end

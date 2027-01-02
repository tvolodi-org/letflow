Code.require_file("../org/org_fixture.exs", __DIR__)

defmodule Letflow.Modules.Exam.AssignmentRoutesTest do
  @moduledoc """
  T-3788 (BP-EXAM-02, last task): `POST/GET /assignments` and `DELETE /assignments/:record_id` of
  the exam module, gated by `:ExamAuthoringWrite` (TENANT_ADMIN). Full pipeline dispatch.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Test
  import Plug.Conn

  alias Letflow.Entities.Record.Latest
  alias Letflow.ExamFixtures
  alias Letflow.Identity
  alias Letflow.Identity.Tenant
  alias Letflow.Identity.User
  alias Letflow.Modules.Exam.Authoring
  alias Letflow.Modules.Exam.Session
  alias Letflow.UserNotifications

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

  defp restrict!(schema, table, row) do
    now = NaiveDateTime.utc_now()

    Repo.insert_all(
      table,
      [Map.merge(%{id: Ecto.UUID.bingenerate(), inserted_at: now, updated_at: now}, row)],
      prefix: schema
    )
  end

  test "A9 an admin denied the exam_assignment type is refused on all three routes", c do
    id =
      assign(c.admin, %{"exam_id" => c.exam_id, "assignee_type" => "all"})
      |> json()
      |> Map.fetch!("record_id")

    restrict!(c.schema, "entity_type_restrictions", %{entity_type: "exam_assignment"})

    create =
      assign(c.admin, %{
        "exam_id" => c.exam_id,
        "assignee_type" => "user",
        "assignee_id" => c.candidate.user_id
      })

    refute create.status in [200, 201]
    refute request("GET", @base <> "?exam_id=#{c.exam_id}", c.admin).status == 200
    refute request("DELETE", "#{@base}/#{id}", c.admin).status == 200

    {:ok, row} = Latest.get(id, "exam_assignment", c.schema)
    assert row.field_values["active"] == true

    assert Repo.aggregate(from(r in Latest, where: r.entity_type == "exam_assignment"), :count,
             prefix: c.schema
           ) == 1
  end

  test "A10 a restricted field is refused on write and redacted on list and withdraw", c do
    restrict!(c.schema, "entity_field_restrictions", %{
      entity_type: "exam_assignment",
      field_name: "deadline"
    })

    refused =
      assign(c.admin, %{
        "exam_id" => c.exam_id,
        "assignee_type" => "all",
        "deadline" => "2027-01-01T10:00:00Z"
      })

    refute refused.status == 201

    # a stored value of a restricted field (written by the module, as the seed task does)
    ExamFixtures.assign!(c.schema, c.exam_id, "all", nil, deadline: "2027-01-01T10:00:00Z")

    [%{"record_id" => id}] =
      json(request("GET", @base <> "?exam_id=#{c.exam_id}", c.admin))["items"]

    list = request("GET", @base <> "?exam_id=#{c.exam_id}", c.admin)
    assert [item] = json(list)["items"]
    refute item["field_values"]["deadline"] == "2027-01-01T10:00:00Z"

    del = request("DELETE", "#{@base}/#{id}", c.admin)
    assert del.status == 200
    refute json(del)["field_values"]["deadline"] == "2027-01-01T10:00:00Z"
    again = request("DELETE", "#{@base}/#{id}", c.admin)
    refute json(again)["field_values"]["deadline"] == "2027-01-01T10:00:00Z"
  end

  test "A15 withdraw is refused when active is restricted; the row stays active", c do
    id =
      assign(c.admin, %{"exam_id" => c.exam_id, "assignee_type" => "all"})
      |> json()
      |> Map.fetch!("record_id")

    restrict!(c.schema, "entity_field_restrictions", %{
      entity_type: "exam_assignment",
      field_name: "active"
    })

    refute request("DELETE", "#{@base}/#{id}", c.admin).status == 200
    {:ok, row} = Latest.get(id, "exam_assignment", c.schema)
    assert row.field_values["active"] == true
  end

  test "A16 uppercase UUIDs are stored lowercase: eligible, listed, no case-variant twin", c do
    body = %{
      "exam_id" => String.upcase(c.exam_id),
      "assignee_type" => "user",
      "assignee_id" => String.upcase(c.candidate.user_id)
    }

    conn = assign(c.admin, body)
    assert conn.status == 201, conn.resp_body
    fv = json(conn)["field_values"]
    assert fv["exam_id"] == c.exam_id
    assert fv["assignee_id"] == c.candidate.user_id

    assert {:error, :not_assigned} != Session.create(c.candidate.user_id, c.exam_id, c.schema)

    list = request("GET", @base <> "?exam_id=#{c.exam_id}", c.admin)
    assert [_one] = json(list)["items"]

    assert assign(c.admin, %{body | "assignee_id" => c.candidate.user_id}).status == 409
  end

  test "A11 an identical retry with the same idempotency_key replays, a new key is 409", c do
    body = %{"exam_id" => c.exam_id, "assignee_type" => "all", "idempotency_key" => "retry-1"}
    first = assign(c.admin, body)
    assert first.status == 201
    retry = assign(c.admin, body)
    assert retry.status in [200, 201], retry.resp_body
    assert json(retry)["record_id"] == json(first)["record_id"]

    assert assign(c.admin, Map.put(body, "idempotency_key", "other")).status == 409

    list = request("GET", @base <> "?exam_id=#{c.exam_id}", c.admin)
    assert length(json(list)["items"]) == 1
  end

  @tag timeout: 180_000
  test "A12 an active match behind 500 newer assignments is still a 409", c do
    target = Ecto.UUID.generate()

    ExamFixtures.assign!(c.schema, c.exam_id, "user", target)

    for _ <- 1..501,
        do: ExamFixtures.assign!(c.schema, c.exam_id, "user", Ecto.UUID.generate())

    conn =
      assign(c.admin, %{
        "exam_id" => c.exam_id,
        "assignee_type" => "user",
        "assignee_id" => target
      })

    assert conn.status == 409, conn.resp_body
  end

  # Independent connections: a plain `spawn_link` has no `$callers`, so in the Sandbox `:auto` mode
  # each process gets its own connection and transaction (a `Task.async` would inherit the test's
  # connection, where advisory locks are reentrant and nothing can race).
  defp in_process(fun) do
    parent = self()
    pid = spawn_link(fn -> send(parent, {:done, self(), fun.()}) end)
    pid
  end

  defp await_process(pid, timeout \\ 10_000) do
    receive do
      {:done, ^pid, result} -> result
    after
      timeout -> flunk("process did not finish")
    end
  end

  # Holds the tuple lock from an independent transaction (and the insert of `attrs`, uncommitted)
  # until released; returns the holder pid once the lock is held.
  defp hold_lock_with_insert(schema, attrs) do
    parent = self()

    holder =
      spawn_link(fn ->
        result =
          Repo.transaction(fn ->
            Repo.query!("SELECT pg_advisory_xact_lock(hashtext($1))", [
              Authoring.assignment_lock_key(attrs.field_values, schema)
            ])

            inserted = Authoring.create_assignment(attrs, schema)
            send(parent, {:locked, self()})

            receive do
              :release -> inserted
            after
              15_000 -> :timeout
            end
          end)

        send(parent, {:done, self(), result})
      end)

    assert_receive {:locked, ^holder}, 10_000
    holder
  end

  defp command(c, key) do
    %{
      entity_type: "exam_assignment",
      field_values: %{
        "exam_id" => c.exam_id,
        "assignee_type" => "all",
        "active" => true,
        "assigned_by" => c.admin.user_id
      },
      actor_id: c.admin.user_id,
      idempotency_key: key
    }
  end

  test "A13 a request with another key waits for the lock holder, then is the duplicate", c do
    holder = hold_lock_with_insert(c.schema, command(c, "race-1"))

    waiter =
      in_process(fn -> Authoring.create_assignment_unique(command(c, "race-2"), c.schema) end)

    # Without the tuple lock the waiter would see no committed twin and insert a second row.
    refute_receive {:done, ^waiter, _}, 500

    send(holder, :release)
    assert {:ok, {:ok, %{is_duplicate: false}}} = await_process(holder)
    assert {:error, :duplicate} = await_process(waiter)

    assert [_one] = Authoring.list_assignments(c.exam_id, c.schema).items
  end

  test "A13b a same-key request that waited for the lock replays, it is not a 409", c do
    holder = hold_lock_with_insert(c.schema, command(c, "race-same"))

    waiter =
      in_process(fn -> Authoring.create_assignment_unique(command(c, "race-same"), c.schema) end)

    refute_receive {:done, ^waiter, _}, 500

    send(holder, :release)
    assert {:ok, {:ok, %{record: first}}} = await_process(holder)
    assert {:ok, %{record: replayed}} = await_process(waiter)
    assert replayed.record_id == first.record_id
    assert [_one] = Authoring.list_assignments(c.exam_id, c.schema).items
  end

  describe "A17 the bell row of the assignment (the slice S1 of the L-06 audit)" do
    test "the candidate's bell carries the row; another user's bell does not", c do
      conn =
        assign(c.admin, %{
          "exam_id" => c.exam_id,
          "assignee_type" => "user",
          "assignee_id" => c.candidate.user_id
        })

      assert conn.status == 201, conn.resp_body

      assert [%{"kind" => "exam_assigned", "ref_id" => ref}] =
               UserNotifications.list(c.schema, c.candidate.user_id).items

      assert ref == json(conn)["record_id"]
      assert UserNotifications.list(c.schema, c.admin.user_id).items == []
    end

    test "an assignment to all writes no row for anybody", c do
      assert assign(c.admin, %{"exam_id" => c.exam_id, "assignee_type" => "all"}).status == 201
      assert UserNotifications.list(c.schema, c.candidate.user_id).items == []
      assert UserNotifications.list(c.schema, c.admin.user_id).items == []
    end
  end

  describe "A14 department (org_unit)" do
    setup c do
      tenant_id = Repo.get_by!(Tenant, slug: c.admin.slug).id

      on_exit(fn ->
        Repo.delete_all(
          from(i in Letflow.Definitions.SolutionPackInstall, where: i.tenant_id == ^tenant_id)
        )

        Repo.delete_all(
          from(b in Letflow.Definitions.SolutionPackArtefactBase,
            where: b.tenant_id == ^tenant_id
          )
        )

        Repo.delete_all(
          from(cp in Letflow.TenantProvisioning.ColumnPromotion,
            where: cp.tenant_id == ^tenant_id
          )
        )
      end)

      {:ok, _} =
        Letflow.Modules.Installs.install("org", Ecto.UUID.generate(),
          prefix: c.schema,
          rationale: "T-3788 test"
        )

      :ok
    end

    test "an active member is eligible, a non-member is not", c do
      unit = Ecto.UUID.generate()
      member = Ecto.UUID.generate()
      outsider = Ecto.UUID.generate()

      Letflow.OrgFixture.create!(
        c.schema,
        "org_unit_membership",
        Letflow.OrgFixture.values("org_unit_membership", "m", %{
          "user_id" => member,
          "org_unit_id" => unit,
          "active" => true
        })
      )

      conn =
        assign(c.admin, %{
          "exam_id" => c.exam_id,
          "assignee_type" => "org_unit",
          "assignee_id" => unit
        })

      assert conn.status == 201, conn.resp_body
      assert json(conn)["field_values"]["assignee_type"] == "org_unit"

      assert {:error, reason} = Session.create(member, c.exam_id, c.schema)
      refute reason == :not_assigned
      assert {:error, :not_assigned} = Session.create(outsider, c.exam_id, c.schema)
    end
  end
end

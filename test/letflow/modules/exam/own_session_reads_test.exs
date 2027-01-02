defmodule Letflow.Modules.Exam.OwnSessionReadsTest do
  @moduledoc """
  REQ-629 AC2 (lib/letflow/entities/own_record_gate.ex): a caller who is not a tenant-wide
  reader reads only their own exam sessions on every generic entity read path, with the type
  grant or without it; the rows hanging off a session are refused; the tenant-wide readers and
  the other tenant are unchanged. Real HTTP through `Letflow.Router` with bearer tokens.

  `async: false`: tenant provisioning needs `Sandbox.mode(:auto)`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Conn
  import Plug.Test

  alias Letflow.Api.Authorization
  alias Letflow.Definitions.SolutionPackArtefactBase
  alias Letflow.Definitions.SolutionPackInstall
  alias Letflow.Entities.EventTypes
  alias Letflow.Entities.ManagedTypes
  alias Letflow.Entities.Records
  alias Letflow.ExamFixtures, as: Fx
  alias Letflow.Identity
  alias Letflow.Identity.User
  alias Letflow.Modules.Exam
  alias Letflow.Modules.Exam.Session
  alias Letflow.Modules.Installs
  alias Letflow.Repository.EntityAttachments
  alias Letflow.TenantFixture
  alias Letflow.TenantProvisioning
  alias Letflow.TenantProvisioning.ColumnPromotion

  @empty %{"items" => [], "next_cursor" => nil}
  @child_types ~w(session_answer session_event session_question session_question_score certificate)
  @full_readers ~w(TENANT_ADMIN PROCESS_DESIGNER PROCESS_OPERATOR TENANT_AUDITOR)

  # ── fixtures ──

  defp request(method, path, ctx, body \\ nil) do
    conn(method, path, if(body, do: Jason.encode!(body), else: nil))
    |> put_req_header("content-type", "application/json")
    |> put_req_header("authorization", "Bearer " <> ctx.plaintext)
    |> put_req_header("x-tenant-slug", ctx.slug)
    |> put_req_header("x-trace-id", "req629-own-trace")
    |> Letflow.Router.call(Letflow.Router.init([]))
  end

  defp reply(conn), do: {conn.status, conn.resp_body}

  defp user_ctx(tenant, roles) do
    user =
      %User{}
      |> Ecto.Changeset.change(%{
        username: "own629-#{Ecto.UUID.generate()}",
        display_name: "REQ-629 user",
        email: "own629-#{Ecto.UUID.generate()}@example.com",
        password_hash: "__NO_PASSWORD_SET__",
        status: :active,
        auth_source: :internal
      })
      |> Repo.insert!(prefix: tenant.schema_name)

    {:ok, %{plaintext: plaintext}} =
      Identity.create_token(user.id, %{roles: roles, expires_at: nil}, prefix: tenant.schema_name)

    Map.merge(tenant, %{plaintext: plaintext, user_id: user.id})
  end

  defp tenant!(slug) do
    fixture = TenantFixture.provisioned_tenant!(slug_prefix: slug)

    on_exit(fn ->
      Repo.delete_all(from(i in SolutionPackInstall, where: i.tenant_id == ^fixture.tenant_id))

      Repo.delete_all(
        from(b in SolutionPackArtefactBase, where: b.tenant_id == ^fixture.tenant_id)
      )

      Repo.delete_all(from(cp in ColumnPromotion, where: cp.tenant_id == ^fixture.tenant_id))
    end)

    schema = fixture.schema_name
    {:ok, _} = EventTypes.seed!(schema)

    assert {:ok, _} =
             Installs.install("exam", Ecto.UUID.generate(),
               prefix: schema,
               rationale: "test: REQ-629"
             )

    Fx.activate_exam_definitions_after_pack_install!(schema)

    %{schema_name: schema, slug: fixture.tenant.slug, tenant_id: fixture.tenant_id}
  end

  defp exam!(schema) do
    category =
      Fx.create_record!(schema, "category", %{"name" => %{"en" => "Math"}, "sort_order" => 1})

    question =
      Fx.create_record!(schema, "question", %{
        "category_id" => category.record_id,
        "difficulty" => "easy",
        "type" => "single",
        "default_locale" => "en",
        "status" => "active",
        "version" => 1,
        "stem" => %{"en" => "Stem?"}
      })

    for {order, correct?} <- [{0, true}, {1, false}] do
      Fx.create_record!(schema, "answer_option", %{
        "question_id" => question.record_id,
        "sort_order" => order,
        "is_correct" => correct?,
        "text" => %{"en" => "Option #{order}"}
      })
    end

    exam =
      Fx.create_record!(schema, "exam", %{
        "title" => %{"en" => "Exam"},
        "status" => "active",
        "time_limit_minutes" => 30,
        "passing_score_pct" => 60.0,
        "max_attempts" => 3,
        "shuffle_questions" => false,
        "shuffle_options" => false,
        "show_answers" => "never",
        "on_tab_switch" => "log",
        "certificate_enabled" => false
      })

    Fx.assign_all!(schema, exam.record_id)

    Fx.create_record!(schema, "exam_question_rule", %{
      "exam_id" => exam.record_id,
      "mode" => "random",
      "category_id" => category.record_id,
      "count" => 1,
      "sort_order" => 0
    })

    %{exam_id: exam.record_id, question_id: question.record_id}
  end

  # The six runtime types are module-managed: written with the exam module's own authority.
  defp runtime_row!(schema, type, field_values) do
    assert {:ok, _} =
             Records.create_record(
               %{
                 entity_type: type,
                 field_values: field_values,
                 actor_id: Ecto.UUID.generate(),
                 idempotency_key: Ecto.UUID.generate()
               },
               schema,
               ManagedTypes.owner_for!(Exam)
             )
  end

  # One session of `user_id`, with one row of every type that hangs off a session.
  defp session!(schema, exam, user_id) do
    assert {:ok, %{id: session_id}} = Session.create(user_id, exam.exam_id, schema)
    now = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()

    runtime_row!(schema, "session_answer", %{
      "session_id" => session_id,
      "question_id" => exam.question_id,
      "selected_option_ids" => [],
      "saved_at" => now,
      "time_spent_seconds" => 1
    })

    runtime_row!(schema, "session_event", %{
      "session_id" => session_id,
      "occurred_at" => now,
      "event_type" => "tab_switch",
      "action_taken" => "log"
    })

    session_id
  end

  # A join whose foreign key `session` owns needs the per-type tables of `exam` and `session`,
  # which no install step of this fixture creates: one promoted column each, before any row is
  # written (a backfill of `exam` rows fails on its generated locale columns).
  defp promote_join_tables!(tenant) do
    for {type, attribute, pg_type, target} <- [
          {"exam", "status", "text", nil},
          {"session", "exam_id", "uuid", "exam"}
        ] do
      column = %{pg_type: pg_type, nullable: true, references_entity: target}

      assert {:ok, [promotion]} =
               TenantProvisioning.register_column_promotion(type, attribute, column, [
                 tenant.tenant_id
               ])

      assert {:ok, _} = TenantProvisioning.run_column_promotion(promotion.id)
    end
  end

  # The two child types that `session!/3` does not write.
  defp score_and_certificate!(schema, exam, session_id) do
    runtime_row!(schema, "session_question_score", %{
      "session_id" => session_id,
      "question_id" => exam.question_id,
      "score" => 1.0,
      "max_score" => 1.0,
      "grading_status" => "graded"
    })

    runtime_row!(schema, "certificate", %{
      "session_id" => session_id,
      "issued_at" => DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
      "candidate_name" => "REQ-629 user",
      "exam_title" => %{"en" => "Exam"},
      "score_pct" => 100.0,
      "branding_snapshot" => %{}
    })
  end

  # Both types restricted and granted to `ctx`: the grant opens the type, not other users' rows.
  defp restrict_and_grant!(ctx, types) do
    now = NaiveDateTime.utc_now()

    for type <- types do
      Repo.insert_all(
        "entity_type_restrictions",
        [%{id: Ecto.UUID.bingenerate(), entity_type: type, inserted_at: now, updated_at: now}],
        prefix: ctx.schema_name,
        on_conflict: :nothing
      )

      Repo.insert_all(
        "user_entity_type_grants",
        [
          %{
            id: Ecto.UUID.bingenerate(),
            user_id: Ecto.UUID.dump!(ctx.user_id),
            entity_type: type,
            inserted_at: now
          }
        ],
        prefix: ctx.schema_name
      )
    end
  end

  # A user of `roles` who also holds the type grants, so a refusal is the rule's, not TypeAccess's.
  defp granted_ctx(tenant, roles) do
    ctx = user_ctx(tenant, roles)
    restrict_and_grant!(ctx, ["session" | @child_types])
    ctx
  end

  defp world!(prepare \\ fn _tenant -> :ok end) do
    tenant = tenant!("own629-a")
    prepare.(tenant)
    exam = exam!(tenant.schema_name)
    worker = user_ctx(tenant, ["TASK_WORKER"])
    other = user_ctx(tenant, ["CANDIDATE"])
    mine = session!(tenant.schema_name, exam, worker.user_id)
    theirs = session!(tenant.schema_name, exam, other.user_id)
    restrict_and_grant!(worker, ["session" | @child_types])

    %{tenant: tenant, exam: exam, worker: worker, other: other, mine: mine, theirs: theirs}
  end

  defp query(ctx, type, extra \\ %{}),
    do: request(:post, "/api/v1/entities/query", ctx, Map.merge(%{"entity_type" => type}, extra))

  defp items(conn) do
    assert conn.status == 200, conn.resp_body
    Jason.decode!(conn.resp_body)["items"]
  end

  defp owners(conn), do: conn |> items() |> Enum.map(& &1["field_values"]["user_id"])

  defp aggregate(ctx, type, extra \\ %{}) do
    body =
      Map.merge(%{"entity_type" => type, "aggregates" => [%{"fn" => "count"}]}, extra)

    request(:post, "/api/v1/entities/query/aggregate", ctx, body)
  end

  defp results(conn) do
    assert conn.status == 200, conn.resp_body
    Jason.decode!(conn.resp_body)["results"]
  end

  defp history(ctx, type, record_id),
    do: request(:get, "/api/v1/entities/records/#{type}/#{record_id}/history", ctx)

  defp attachments(ctx, type, record_id),
    do: request(:get, "/api/v1/entities/records/#{type}/#{record_id}/attachments", ctx)

  # ── the rule ──

  describe "a task worker" do
    test "query: only their own sessions, whatever the filter says" do
      w = world!()

      assert owners(query(w.worker, "session")) == [w.worker.user_id]

      theirs_filter = %{
        "filters" => [%{"field" => "user_id", "op" => "eq", "value" => w.other.user_id}]
      }

      assert Jason.decode!(query(w.worker, "session", theirs_filter).resp_body) == @empty

      # a worker with the grant and no session of their own: nothing
      stranger = granted_ctx(w.tenant, ["TASK_WORKER"])
      assert items(query(stranger, "session")) == []
    end

    test "query: the rows of a session and a join onto sessions are the absent type" do
      w = world!()
      absent = reply(query(w.worker, "no_such_type_629"))

      for type <- @child_types do
        assert reply(query(w.worker, type)) == absent, type
      end

      join_session = %{"join" => [%{"entity_type" => "session", "fk" => "fk_session_exam_id"}]}
      assert reply(query(w.worker, "exam", join_session)) == absent
    end

    test "aggregate: counts their own session only; the child types are not found" do
      w = world!()

      assert results(aggregate(w.worker, "session")) ==
               results(
                 aggregate(w.worker, "session", %{
                   "filters" => [
                     %{"field" => "user_id", "op" => "eq", "value" => w.worker.user_id}
                   ]
                 })
               )

      assert [%{} = row] = results(aggregate(w.worker, "session"))
      assert 1 in Map.values(row["values"] || row)

      by_user = %{"group_by" => [%{"field" => "user_id"}]}
      refute aggregate(w.worker, "session", by_user).resp_body =~ w.other.user_id

      absent = reply(aggregate(w.worker, "no_such_type_629"))
      assert {404, _} = absent

      for type <- @child_types do
        assert reply(aggregate(w.worker, type)) == absent, type
      end
    end

    test "record by id: another user's history is the not-found of an unknown record" do
      w = world!()

      assert history(w.worker, "session", w.mine).status == 200

      unknown = reply(history(w.worker, "session", Ecto.UUID.generate()))
      assert {404, _} = unknown
      assert reply(history(w.worker, "session", w.theirs)) == unknown
    end

    test "record by id: another user's attachments are not listed or served" do
      w = world!()

      {:ok, attachment} =
        EntityAttachments.upload(
          %{
            entity_type: "session",
            record_id: w.theirs,
            raw_bytes: "OTHER-USERS-FILE",
            file_name: "theirs.txt",
            content_type: "text/plain",
            uploaded_by: w.other.user_id,
            description: nil
          },
          prefix: w.tenant.schema_name
        )

      admin = granted_ctx(w.tenant, ["TENANT_ADMIN"])
      assert attachments(admin, "session", w.theirs).resp_body =~ "theirs.txt"

      assert items(attachments(w.worker, "session", w.theirs)) == []

      path =
        "/api/v1/entities/records/session/#{w.theirs}/attachments/#{attachment.id}"

      assert request(:get, path, w.worker).status == 404
      assert request(:get, path, admin).resp_body == "OTHER-USERS-FILE"
    end

    test "record by id: another user's session child rows have no history and no attachments" do
      w = world!()
      schema = w.tenant.schema_name
      score_and_certificate!(schema, w.exam, w.theirs)
      admin = granted_ctx(w.tenant, ["TENANT_ADMIN"])

      of_theirs = %{
        "filters" => [%{"field" => "session_id", "op" => "eq", "value" => w.theirs}]
      }

      for type <- @child_types do
        assert [%{"record_id" => record_id}] = items(query(admin, type, of_theirs)), type

        {:ok, attachment} =
          EntityAttachments.upload(
            %{
              entity_type: type,
              record_id: record_id,
              raw_bytes: "OTHER-USERS-#{type}",
              file_name: "theirs.txt",
              content_type: "text/plain",
              uploaded_by: w.other.user_id,
              description: nil
            },
            prefix: schema
          )

        path = "/api/v1/entities/records/#{type}/#{record_id}/attachments/#{attachment.id}"

        # control: the row, its history and its file exist
        assert history(admin, type, record_id).status == 200, type
        assert request(:get, path, admin).resp_body == "OTHER-USERS-#{type}"

        unknown = reply(history(w.worker, type, Ecto.UUID.generate()))
        assert {404, _} = unknown
        assert reply(history(w.worker, type, record_id)) == unknown, type

        assert items(attachments(w.worker, type, record_id)) == [], type
        assert request(:get, path, w.worker).status == 404, type
      end
    end

    test "query: sessions as the primary of a join, and as a through entity" do
      w = world!(&promote_join_tables!/1)
      admin = granted_ctx(w.tenant, ["TENANT_ADMIN"])
      join_exam = %{"join" => [%{"entity_type" => "exam", "fk" => "fk_session_exam_id"}]}

      assert length(items(query(admin, "session", join_exam))) == 2

      joined = query(w.worker, "session", join_exam)
      assert [_own_row] = items(joined)
      assert joined.resp_body =~ w.worker.user_id
      refute joined.resp_body =~ w.other.user_id
      refute joined.resp_body =~ w.theirs

      through_session = %{
        "join" => [
          %{"entity_type" => "exam", "through" => "session", "fk" => "fk_session_exam_id"}
        ]
      }

      assert items(query(admin, "exam", through_session)) != []

      assert reply(query(w.worker, "exam", through_session)) ==
               reply(query(w.worker, "no_such_type_629"))
    end

    test "export and the candidate routes stay closed to a task worker" do
      w = world!()

      export =
        request(:post, "/api/v1/entities/records/session/export", w.worker, %{
          "entity_type" => "session"
        })

      assert export.status == 403

      assert request(:get, "/api/v1/modules/exam/exam-sessions/#{w.theirs}", w.worker).status ==
               403

      candidate = user_ctx(w.tenant, ["CANDIDATE", "TASK_WORKER"])

      assert request(:get, "/api/v1/modules/exam/exam-sessions/#{w.theirs}", candidate).status ==
               404

      refute request(:get, "/api/v1/modules/exam/exam-sessions/mine", candidate).resp_body =~
               w.theirs
    end

    test "a storekeeper, who is not a tenant-wide reader either, reads no other user's session" do
      w = world!()
      storekeeper = granted_ctx(w.tenant, ["STOREKEEPER"])

      assert items(query(storekeeper, "session")) == []
      assert history(storekeeper, "session", w.theirs).status == 404
    end

    test "with a second, tenant-wide reading role the read is tenant-wide" do
      w = world!()
      both = granted_ctx(w.tenant, ["TASK_WORKER", "PROCESS_OPERATOR"])

      assert Enum.sort(owners(query(both, "session"))) ==
               Enum.sort([w.worker.user_id, w.other.user_id])
    end
  end

  describe "what the tenant-wide readers read is unchanged" do
    test "sessions, their rows, counts and history" do
      w = world!()
      all = Enum.sort([w.worker.user_id, w.other.user_id])

      for role <- @full_readers do
        ctx = granted_ctx(w.tenant, [role])

        assert Enum.sort(owners(query(ctx, "session"))) == all, role
        assert length(items(query(ctx, "session_answer"))) == 2, role
        assert length(items(query(ctx, "session_question"))) == 2, role
        assert [row] = results(aggregate(ctx, "session"))
        assert 2 in Map.values(row["values"] || row), role
        assert history(ctx, "session", w.theirs).status == 200, role
      end
    end

    test "the reader set is exactly the holders of TasksReadAll" do
      readers =
        for role <- Authorization.roles(), Authorization.reads_all_tasks?([role], true), do: role

      assert Enum.sort(readers) ==
               Enum.sort(~w(PLATFORM_ADMIN TENANT_ADMIN PROCESS_DESIGNER PROCESS_OPERATOR
                            TENANT_AUDITOR)a)
    end
  end

  describe "another tenant (INV-10)" do
    test "a worker of tenant A never reads a session of tenant B, and B's reads are B's" do
      w = world!()
      tenant_b = tenant!("own629-b")
      exam_b = exam!(tenant_b.schema_name)
      admin_b = user_ctx(tenant_b, ["TENANT_ADMIN"])
      # same user id in both tenants' session rows is still B's data, not A's
      session_b = session!(tenant_b.schema_name, exam_b, w.worker.user_id)

      forged = %{"tenant_id" => tenant_b.slug, "prefix" => tenant_b.schema_name}
      conn = query(w.worker, "session", forged)
      assert Enum.map(items(conn), & &1["record_id"]) == [w.mine]
      refute conn.resp_body =~ session_b

      assert history(w.worker, "session", session_b).status == 404
      assert Enum.map(items(query(admin_b, "session")), & &1["record_id"]) == [session_b]
    end
  end
end

defmodule Letflow.Documents.OfficialFormTemplatesTest do
  @moduledoc """
  T-1982 / decision 0089 D5, slice S4a: `Letflow.Documents.OfficialFormTemplates` (context level;
  the routes and the permission are S4b). IDs U1-U4, A1-A4, R1, B1-B2, G1, X1, D1-D2 of the design.
  """

  use Letflow.DataCase, async: false

  import Letflow.DocumentSqlFixture

  alias Letflow.Documents.FormTemplate
  alias Letflow.Documents.OfficialFormTemplates, as: OFT
  alias Letflow.FormTemplateDocx, as: D

  @alice "0d5f6f55-5a3c-4b2e-9a27-6a7d7a4a1c11"
  @bob "1e6a7a66-6b4d-4c3f-8b38-7b8e8b5b2d22"
  @sentinel "SENTINEL-1982-literal"
  @eicar "X5O!P%@AP[4\\PZX54(P^)7CC)7}$EICAR-STANDARD-ANTIVIRUS-TEST-FILE!$H+H*"
  @actions ~w(document.official_form_template_uploaded document.official_form_template_activated
              document.official_form_template_retired document.official_form_template_rolled_back)
  @audit_keys ~w(actor_id form locale reason_code rollback_of self_activated sha256 superseded_id
                 template_id version_no)

  defmodule InfectedScanner do
    def scan(_, _), do: {:ok, :infected, "x"}
  end

  defmodule DownScanner do
    def scan(_, _), do: raise("scanner down")
  end

  setup do
    %{schema_name: schema, tenant_id: tenant_id} = provisioned_tenant!("t1982-oft")
    %{schema: schema, tenant_id: tenant_id}
  end

  defp raw(extra_xml \\ ""), do: D.valid("z2") |> D.body(extra_xml) |> D.zip()

  defp upload!(ctx, locale \\ "ru", actor \\ @alice) do
    {:ok, row} = OFT.upload(ctx.schema, %{form: "z2", locale: locale, bytes: raw()}, actor)
    row
  end

  defp activate!(ctx, row, actor \\ @alice) do
    {:ok, row} = OFT.activate(ctx.schema, row.id, %{reason_code: "go_live"}, actor)
    row
  end

  defp audit_rows(ctx) do
    %{rows: rows} =
      exec!(
        "SELECT action, after_state::text FROM #{table(ctx.schema, "audit_entries")} WHERE action = ANY($1) ORDER BY timestamp, id",
        [@actions]
      )

    Enum.map(rows, fn [action, state] -> {action, Jason.decode!(state)} end)
  end

  defp count(ctx),
    do:
      exec!("SELECT count(*) FROM #{table(ctx.schema, "official_form_templates")}").rows
      |> hd()
      |> hd()

  # An outdated template: stored raw (the context refuses to store it), as a later release would leave it.
  defp insert_outdated!(ctx, status, activated? \\ false) do
    bytes = D.valid("z2") |> D.refused() |> D.zip()
    id = Ecto.UUID.generate()

    exec!(
      """
      INSERT INTO #{table(ctx.schema, "official_form_templates")}
        (id, tenant_id, form_id, locale, version_no, status, content, byte_size, sha256, summary,
         created_by, activated_by, activated_at, retired_at, inserted_at, updated_at)
      VALUES ($1::uuid, $2::uuid, 'z2', 'kk', 50, $3, $4, $5, repeat('a', 64), '{}'::jsonb, $6::uuid,
         CASE WHEN $7 THEN $6::uuid END, CASE WHEN $7 THEN now() END,
         CASE WHEN $3 = 'retired' THEN now() END, now(), now())
      """,
      [id, ctx.tenant_id, status, bytes, byte_size(bytes), @alice, activated?]
    )

    id
  end

  defp force_audit_fail(ctx) do
    exec!(
      "ALTER TABLE #{table(ctx.schema, "audit_entries")} ADD CONSTRAINT force_fail CHECK (false) NOT VALID"
    )
  end

  describe "upload" do
    test "U1 stores the checker's bytes as a draft, versions per pair", ctx do
      source = raw()
      {:ok, checked} = FormTemplate.check("z2", source)
      {:ok, row} = OFT.upload(ctx.schema, %{form: "z2", locale: "ru", bytes: source}, @alice)

      assert row.status == "draft"
      assert row.version_no == 1
      assert row.content == checked.bytes
      assert row.content != source
      assert row.sha256 == :crypto.hash(:sha256, row.content) |> Base.encode16(case: :lower)
      assert row.byte_size == byte_size(row.content)
      assert row.tenant_id == ctx.tenant_id
      assert row.created_by == @alice
      assert upload!(ctx).version_no == 2
      assert upload!(ctx, "kk").version_no == 1
      assert [{"document.official_form_template_uploaded", _} | _] = audit_rows(ctx)
    end

    test "U2 a refused upload writes no row and no audit", ctx do
      pkg = D.valid("z2") |> Map.put("word/vbaProject.bin", "x")

      assert {:error, {:refused, [%{} | _] = refusals}} =
               OFT.upload(ctx.schema, %{form: "z2", locale: "ru", bytes: D.zip(pkg)}, @alice)

      assert Enum.all?(refusals, &is_atom(&1.code))
      assert count(ctx) == 0
      assert audit_rows(ctx) == []
    end

    test "U2b a freely written template is stored with its warnings and activates", ctx do
      free = D.valid("z2") |> D.remove("org_name") |> D.body(D.p("nope")) |> D.zip()

      assert {:ok, row} = OFT.upload(ctx.schema, %{form: "z2", locale: "ru", bytes: free}, @alice)
      assert {:ok, %{summary: summary}} = OFT.get(ctx.schema, row.id)
      assert [%{"code" => "unknown_name", "name" => "nope"}] = summary["warnings"]
      assert %{status: "active"} = activate!(ctx, row)
    end

    test "U3 input refusals write nothing", ctx do
      good = raw()

      for {attrs, actor, reason} <- [
            {%{form: "zz9", locale: "ru", bytes: good}, @alice, :unknown_form},
            {%{form: "z2", locale: "en", bytes: good}, @alice, :invalid_locale},
            {%{form: "z2", locale: "ru", bytes: nil}, @alice, :invalid_bytes},
            {%{form: "z2", locale: "ru", bytes: good}, "x", :invalid_actor}
          ] do
        assert {:error, {:unprocessable, ^reason}} = OFT.upload(ctx.schema, attrs, actor)
      end

      assert count(ctx) == 0
      assert audit_rows(ctx) == []
    end

    test "U4 a scanner verdict refuses and writes nothing", ctx do
      assert {:error, {:refused, [%{code: :infected} | _]}} =
               OFT.upload(ctx.schema, %{form: "z2", locale: "ru", bytes: raw()}, @alice,
                 scanner: InfectedScanner
               )

      eicar = D.valid("z2") |> Map.put("word/styles.xml", "<x><!--#{@eicar}--></x>") |> D.zip()

      assert {:error, {:refused, [%{code: :infected}]}} =
               OFT.upload(ctx.schema, %{form: "z2", locale: "ru", bytes: eicar}, @alice)

      assert count(ctx) == 0
    end
  end

  describe "activate" do
    test "A1 activates a draft and records self_activated", ctx do
      row = upload!(ctx)
      active = activate!(ctx, row)
      assert active.status == "active"
      assert active.activated_by == @alice
      assert active.reason_code == "go_live"
      assert %DateTime{} = active.activated_at

      [_, {"document.official_form_template_activated", after_state}] = audit_rows(ctx)
      assert after_state["self_activated"] == true
      assert after_state["superseded_id"] == nil

      other = upload!(ctx, "kk")
      activate!(ctx, other, @bob)
      assert [_, _, _, {_, second}] = audit_rows(ctx)
      assert second["self_activated"] == false
    end

    test "A2 activating v2 retires v1 as superseded", ctx do
      v1 = activate!(ctx, upload!(ctx))
      v2 = activate!(ctx, upload!(ctx))
      {:ok, old} = OFT.get(ctx.schema, v1.id)
      assert old.status == "retired"
      assert old.reason_code == "superseded"
      assert %DateTime{} = old.retired_at
      assert v2.version_no == 2

      assert [%{status: "active"}] =
               Enum.filter(
                 elem(OFT.list(ctx.schema, %{form: "z2", locale: "ru"}), 1),
                 &(&1.status == "active")
               )

      rows = audit_rows(ctx)
      {_, after_state} = List.last(rows)
      assert after_state["superseded_id"] == v1.id
      assert Enum.count(rows, fn {a, _} -> a =~ "retired" end) == 0
    end

    test "A3 reason and status refusals write no audit", ctx do
      draft = upload!(ctx)
      before = length(audit_rows(ctx))

      for bad <- [%{}, %{reason_code: "Bad Code"}, %{reason_code: nil}, nil] do
        assert {:error, {:unprocessable, :invalid_reason_code}} =
                 OFT.activate(ctx.schema, draft.id, bad, @alice)
      end

      active = activate!(ctx, draft)
      before = before + 1

      assert {:error, {:conflict, :not_a_draft}} =
               OFT.activate(ctx.schema, active.id, %{reason_code: "x"}, @alice)

      {:ok, _} = OFT.retire(ctx.schema, active.id, %{reason_code: "x"}, @alice)

      assert {:error, {:conflict, :not_a_draft}} =
               OFT.activate(ctx.schema, active.id, %{reason_code: "x"}, @alice)

      assert length(audit_rows(ctx)) == before + 1
    end

    test "A4 the re-check refuses an outdated draft and changes nothing", ctx do
      current = activate!(ctx, upload!(ctx, "kk"))
      id = insert_outdated!(ctx, "draft")
      before = audit_rows(ctx)

      assert {:error, {:refused, refusals}} =
               OFT.activate(ctx.schema, id, %{reason_code: "x"}, @bob)

      assert Enum.any?(refusals, &(&1.code == :tracked_change))
      assert {:ok, %{status: "draft"}} = OFT.get(ctx.schema, id)
      assert {:ok, %{status: "active"}} = OFT.get(ctx.schema, current.id)
      assert audit_rows(ctx) == before
    end
  end

  describe "retire" do
    test "R1 retires a draft and an active row, once", ctx do
      draft = upload!(ctx)

      assert {:ok, %{status: "retired"}} =
               OFT.retire(ctx.schema, draft.id, %{reason_code: "drop"}, @alice)

      active = activate!(ctx, upload!(ctx))

      assert {:ok, %{status: "retired", retired_at: %DateTime{}, reason_code: "old"}} =
               OFT.retire(ctx.schema, active.id, %{reason_code: "old"}, @bob)

      assert {:error, {:conflict, :not_retirable}} =
               OFT.retire(ctx.schema, active.id, %{reason_code: "old"}, @bob)

      assert {:error, {:unprocessable, :invalid_reason_code}} =
               OFT.retire(ctx.schema, draft.id, %{}, @bob)

      retired = Enum.filter(audit_rows(ctx), fn {a, _} -> a =~ "_retired" end)
      assert length(retired) == 2
    end
  end

  describe "rollback" do
    test "B1 copies the bytes into a new active version", ctx do
      v1 = activate!(ctx, upload!(ctx))
      v2 = activate!(ctx, upload!(ctx))

      assert {:ok, v3} = OFT.rollback(ctx.schema, v1.id, %{reason_code: "undo"}, @bob)
      assert v3.status == "active"
      assert v3.version_no == 3
      assert v3.sha256 == v1.sha256
      assert v3.content == v1.content
      assert v3.rollback_of == v1.id
      assert v3.activated_by == @bob
      assert {:ok, %{status: "retired", reason_code: "superseded"}} = OFT.get(ctx.schema, v2.id)

      assert {:ok, %{status: "retired", reason_code: "superseded"} = old} =
               OFT.get(ctx.schema, v1.id)

      assert old.version_no == 1

      {action, after_state} = List.last(audit_rows(ctx))
      assert action == "document.official_form_template_rolled_back"
      assert after_state["rollback_of"] == v1.id
      assert after_state["superseded_id"] == v2.id
      assert after_state["template_id"] == v3.id

      assert audit_rows(ctx)
             |> Enum.count(fn {_, a} -> a["template_id"] == v3.id end) == 1
    end

    test "B2 refusals write nothing", ctx do
      draft = upload!(ctx)
      active = activate!(ctx, upload!(ctx))
      discarded = upload!(ctx)
      {:ok, _} = OFT.retire(ctx.schema, discarded.id, %{reason_code: "x"}, @alice)
      outdated = insert_outdated!(ctx, "retired", true)
      before = {count(ctx), audit_rows(ctx)}

      for id <- [draft.id, active.id, discarded.id] do
        assert {:error, {:conflict, :not_rollbackable}} =
                 OFT.rollback(ctx.schema, id, %{reason_code: "x"}, @alice)
      end

      assert {:error, {:refused, refusals}} =
               OFT.rollback(ctx.schema, outdated, %{reason_code: "x"}, @alice)

      assert Enum.any?(refusals, &(&1.code == :tracked_change))
      assert {count(ctx), audit_rows(ctx)} == before
    end
  end

  describe "standard_version (REQ-944 part 2)" do
    defp std(ctx, id) do
      exec!(
        "SELECT standard_version FROM #{table(ctx.schema, "official_form_templates")} WHERE id = $1::uuid",
        [id]
      ).rows
      |> hd()
      |> hd()
    end

    defp starter_hex(form) do
      {:ok, a} = FormTemplate.starter(form)
      {:ok, b} = FormTemplate.starter(form)
      assert a == b
      Base.encode16(:crypto.hash(:sha256, a), case: :lower)
    end

    test "S0 the starter is deterministic and standard_version(form) is the SHA-256 of its bytes" do
      assert OFT.standard_version("z2") == {:ok, starter_hex("z2")}
      assert OFT.standard_version("no_such_form") == :unknown
      assert OFT.standard_version(nil) == :unknown
    end

    test "S1 the copy action stores the 64-character standard of today", ctx do
      form = hd(Letflow.CountryPack.print_forms("KZ"))
      assert {:ok, row} = OFT.copy_default(ctx.schema, form, "ru", @alice, "KZ")
      assert row.standard_version =~ ~r/\A[0-9a-f]{64}\z/
      assert {:ok, row.standard_version} == OFT.standard_version(form)
      assert std(ctx, row.id) == row.standard_version
    end

    test "S2 an upload inherits the newest row of the pair, in every status", ctx do
      old = insert_outdated!(ctx, "retired", true)
      assert std(ctx, old) == "unknown"
      # the newest row of the pair (kk, version 50) is 'unknown': passed on
      {:ok, kk} = OFT.upload(ctx.schema, %{form: "z2", locale: "kk", bytes: raw()}, @alice)
      assert kk.standard_version == "unknown"

      # another locale is another pair: it does not inherit
      ru = upload!(ctx)
      assert ru.standard_version == starter_hex("z2")

      for status <- [:draft, :active, :retired] do
        loc = if status == :draft, do: "default", else: "ru"
        base = if status == :draft, do: upload!(ctx, "default"), else: upload!(ctx, loc)

        base =
          case status do
            :draft ->
              base

            :active ->
              activate!(ctx, base)

            :retired ->
              {:ok, r} = OFT.retire(ctx.schema, base.id, %{reason_code: "x"}, @alice)
              r
          end

        mark = "b" <> String.duplicate("0", 63)

        exec!("ALTER TABLE #{table(ctx.schema, "official_form_templates")} DISABLE TRIGGER USER")

        exec!(
          "UPDATE #{table(ctx.schema, "official_form_templates")} SET standard_version = $1 WHERE id = $2::uuid",
          [mark, base.id]
        )

        exec!("ALTER TABLE #{table(ctx.schema, "official_form_templates")} ENABLE TRIGGER USER")
        assert upload!(ctx, loc).standard_version == mark
      end
    end

    test "S3 an upload with no earlier row stores the standard of today", ctx do
      assert upload!(ctx, "kk").standard_version == starter_hex("z2")
    end

    test "S4 the rollback copies the source row's value, also 'unknown'", ctx do
      tbl = table(ctx.schema, "official_form_templates")
      mark = "c" <> String.duplicate("0", 63)
      refute mark == starter_hex("z2")

      v1 = upload!(ctx)
      exec!("ALTER TABLE #{tbl} DISABLE TRIGGER USER")
      exec!("UPDATE #{tbl} SET standard_version = $1 WHERE id = $2::uuid", [mark, v1.id])
      exec!("ALTER TABLE #{tbl} ENABLE TRIGGER USER")
      activate!(ctx, v1)
      activate!(ctx, upload!(ctx))
      assert {:ok, v3} = OFT.rollback(ctx.schema, v1.id, %{reason_code: "undo"}, @bob)
      assert v3.standard_version == mark

      # a checkable retired copy that predates the column ('unknown') passes 'unknown' on
      id = Ecto.UUID.generate()
      bytes = raw()

      exec!(
        """
        INSERT INTO #{tbl}
          (id, tenant_id, form_id, locale, version_no, status, content, byte_size, sha256, summary,
           created_by, activated_by, activated_at, retired_at, inserted_at, updated_at)
        VALUES ($1::uuid, $2::uuid, 'z2', 'default', 50, 'retired', $3, $4, repeat('a', 64), '{}'::jsonb,
           $5::uuid, $5::uuid, now(), now(), now(), now())
        """,
        [id, ctx.tenant_id, bytes, byte_size(bytes), @alice]
      )

      assert std(ctx, id) == "unknown"
      assert {:ok, new} = OFT.rollback(ctx.schema, id, %{reason_code: "undo"}, @bob)
      assert new.standard_version == "unknown"
    end

    test "S6 activate and retire leave the column as it was", ctx do
      d = upload!(ctx)
      a = activate!(ctx, d)
      assert a.standard_version == d.standard_version
      {:ok, r} = OFT.retire(ctx.schema, a.id, %{reason_code: "x"}, @alice)
      assert r.standard_version == d.standard_version
      assert std(ctx, d.id) == d.standard_version
    end
  end

  describe "read" do
    test "G1 list is metadata only, ordered and filtered; get has content", ctx do
      a = upload!(ctx, "ru")
      upload!(ctx, "ru")
      upload!(ctx, "kk")

      assert {:ok, rows} = OFT.list(ctx.schema)
      assert Enum.map(rows, &{&1.locale, &1.version_no}) == [{"kk", 1}, {"ru", 2}, {"ru", 1}]
      refute Enum.any?(rows, &Map.has_key?(&1, :content))
      assert {:ok, [_, _]} = OFT.list(ctx.schema, %{locale: "ru"})
      assert {:ok, [_, _, _]} = OFT.list(ctx.schema, %{form: "z2"})
      assert {:ok, []} = OFT.list(ctx.schema, %{form: "z3"})
      assert {:ok, %{content: content}} = OFT.get(ctx.schema, a.id)
      assert byte_size(content) > 0
    end
  end

  describe "tenant isolation" do
    test "X1 another tenant's id is not found, identical to absent and malformed", ctx do
      %{schema_name: other} = provisioned_tenant!("t1982-oft-b")
      {:ok, theirs} = OFT.upload(other, %{form: "z2", locale: "ru", bytes: raw()}, @bob)
      absent = Ecto.UUID.generate()
      args = %{reason_code: "x"}

      for id <- [theirs.id, absent, "not-a-uuid", nil] do
        assert {:error, :not_found} = OFT.get(ctx.schema, id)
        assert {:error, :not_found} = OFT.activate(ctx.schema, id, args, @alice)
        assert {:error, :not_found} = OFT.retire(ctx.schema, id, args, @alice)
        assert {:error, :not_found} = OFT.rollback(ctx.schema, id, args, @alice)
      end

      assert {:ok, %{status: "draft"}} = OFT.get(other, theirs.id)
      assert {:ok, []} = OFT.list(ctx.schema)

      hostile = %{
        form: "z2",
        locale: "ru",
        bytes: raw(),
        tenant_id: Ecto.UUID.generate(),
        version_no: 99,
        status: "active",
        created_by: @bob
      }

      assert {:ok, row} = OFT.upload(ctx.schema, hostile, @alice)

      assert {row.tenant_id, row.version_no, row.status, row.created_by} ==
               {ctx.tenant_id, 1, "draft", @alice}
    end
  end

  describe "audit" do
    test "D1 the key set is fixed and no template content reaches an audit row", ctx do
      sentinel = "<w:p><w:r><w:t>#{@sentinel}</w:t></w:r></w:p>"
      source = raw(sentinel)
      {:ok, row} = OFT.upload(ctx.schema, %{form: "z2", locale: "ru", bytes: source}, @alice)
      activated = activate!(ctx, row)
      _v2 = activate!(ctx, upload!(ctx))
      {:ok, v3} = OFT.rollback(ctx.schema, activated.id, %{reason_code: "undo"}, @bob)
      {:ok, _} = OFT.retire(ctx.schema, v3.id, %{reason_code: "x"}, @bob)

      rows = audit_rows(ctx)
      assert rows |> Enum.map(&elem(&1, 0)) |> Enum.uniq() |> Enum.sort() == Enum.sort(@actions)

      for {_, after_state} <- rows do
        assert after_state |> Map.keys() |> Enum.sort() == @audit_keys
      end

      %{rows: texts} =
        exec!(
          "SELECT row_to_json(a)::text FROM #{table(ctx.schema, "audit_entries")} a WHERE action = ANY($1)",
          [@actions]
        )

      json = Enum.join(List.flatten(texts))
      raw_sha = :crypto.hash(:sha256, source) |> Base.encode16(case: :lower)
      refute json =~ @sentinel
      refute json =~ raw_sha
      refute json =~ "Times New Roman"
      refute json =~ "summary"
    end

    test "D2 a failing audit write leaves nothing behind", ctx do
      draft = upload!(ctx)
      force_audit_fail(ctx)
      rows = count(ctx)

      assert_raise Ecto.ConstraintError, fn ->
        OFT.upload(ctx.schema, %{form: "z2", locale: "ru", bytes: raw()}, @alice)
      end

      assert_raise Ecto.ConstraintError, fn ->
        OFT.activate(ctx.schema, draft.id, %{reason_code: "x"}, @bob)
      end

      assert count(ctx) == rows
      assert {:ok, %{status: "draft"}} = OFT.get(ctx.schema, draft.id)
    end
  end

  describe "print fallback (REQ-943)" do
    alias Letflow.CompanyTemplateFixture, as: C

    @fallback "document.official_form_template_fallback"

    defp fallback_rows(ctx) do
      %{rows: rows} =
        exec!(
          "SELECT actor_id::text, resource_id, after_state::text FROM #{table(ctx.schema, "audit_entries")} WHERE action = $1 ORDER BY timestamp, id",
          [@fallback]
        )

      Enum.map(rows, fn [actor, id, state] -> {actor, id, Jason.decode!(state)} end)
    end

    defp print(ctx, lang, opts \\ [actor_id: @bob]),
      do: OFT.print_docx(ctx.schema, "z2", %{}, lang, opts)

    test "F1 two fallback prints of one copy on one UTC day leave one row with the actor of the print",
         ctx do
      id = C.outdated!(ctx.schema, ctx.tenant_id, "z2", "kk")

      assert {:fallback, [:tracked_change]} = print(ctx, "kk")
      assert {:fallback, [:tracked_change]} = print(ctx, "kk", actor_id: @alice)

      assert [{@bob, ^id, state}] = fallback_rows(ctx)
      assert Enum.sort(Map.keys(state)) == Enum.sort(["codes" | @audit_keys])

      assert %{
               "template_id" => ^id,
               "form" => "z2",
               "locale" => "kk",
               "version_no" => 50,
               "actor_id" => @bob,
               "codes" => ["tracked_change"]
             } = state

      refute inspect(state) =~ "SKIN"
    end

    test "F2 another copy writes its own row; the same copy writes again the next UTC day", ctx do
      kk = C.outdated!(ctx.schema, ctx.tenant_id, "z2", "kk")
      ru = C.outdated!(ctx.schema, ctx.tenant_id, "z2", "ru")

      assert {:fallback, _} = print(ctx, "kk")
      assert {:fallback, _} = print(ctx, "ru")
      assert Enum.map(fallback_rows(ctx), &elem(&1, 1)) == [kk, ru]

      tomorrow = DateTime.add(DateTime.utc_now(), 1, :day)
      assert {:fallback, _} = print(ctx, "kk", actor_id: @bob, now: tomorrow)
      assert Enum.map(fallback_rows(ctx), &elem(&1, 1)) == [kk, ru, kk]
    end

    test "F3 a passing print, a print with no copy and a scanner-down print write no row", ctx do
      assert :standard = print(ctx, "ru")

      C.active!(ctx.schema, "z2", "ru")
      assert {:ok, _bytes} = print(ctx, "ru")

      assert {:error, :form_template_unavailable} =
               print(ctx, "ru", actor_id: @bob, scanner: DownScanner)

      assert fallback_rows(ctx) == []
    end

    test "F4 no valid actor: the print still falls back, no row, one warning", ctx do
      C.outdated!(ctx.schema, ctx.tenant_id, "z2", "ru")

      for opts <- [[], [actor_id: "nobody"]] do
        log =
          ExUnit.CaptureLog.capture_log([level: :warning], fn ->
            assert {:fallback, _} = print(ctx, "ru", opts)
          end)

        assert length(Regex.scan(~r/fallback not audited/, log)) == 1
      end

      assert fallback_rows(ctx) == []
    end

    test "own_state/4 reports none, usable, outdated and unknown and writes nothing", ctx do
      assert OFT.own_state(ctx.schema, "z2", "ru") == :none

      C.active!(ctx.schema, "z2", "ru")
      assert OFT.own_state(ctx.schema, "z2", "ru") == :usable
      assert OFT.own_state(ctx.schema, "z2", "ru", scanner: DownScanner) == :unknown

      C.outdated!(ctx.schema, ctx.tenant_id, "z2", "kk")
      assert OFT.own_state(ctx.schema, "z2", "kk") == :outdated
      assert fallback_rows(ctx) == []
    end
  end

  describe "standard_outdated?/2 (REQ-944 part 3)" do
    test "L4 equal false, different true, unknown false, no starter false" do
      {:ok, hex} = OFT.standard_version("da1")
      refute OFT.standard_outdated?("da1", hex)
      assert OFT.standard_outdated?("da1", String.duplicate("b", 64))
      refute OFT.standard_outdated?("da1", "unknown")
      refute OFT.standard_outdated?("nosuchform", String.duplicate("b", 64))
      refute OFT.standard_outdated?("da1", nil)
    end
  end

  # REQ-944 part 5: the one click that takes the new standard. The screen (the web test of
  # OfficialFormTemplatesPage) makes the two calls; the store keeps the facts of the pair.
  describe "the one click that takes the new standard (REQ-944 part 5)" do
    # The copy that is behind the standard: the column is immutable, so the trigger is off for
    # the one statement that writes the standard of an older release.
    defp behind_the_standard!(ctx, row) do
      tbl = table(ctx.schema, "official_form_templates")
      older = "b" <> String.duplicate("0", 63)

      exec!("ALTER TABLE #{tbl} DISABLE TRIGGER USER")
      exec!("UPDATE #{tbl} SET standard_version = $1 WHERE id = $2::uuid", [older, row.id])
      exec!("ALTER TABLE #{tbl} ENABLE TRIGGER USER")

      older
    end

    defp active_ids(ctx) do
      %{rows: rows} =
        exec!(
          "SELECT id::text FROM #{table(ctx.schema, "official_form_templates")} WHERE status = 'active' ORDER BY id"
        )

      Enum.map(rows, &hd/1)
    end

    test "Q1 the copy is a draft of the next version, the copy that was behind is retired and nothing is active that was not active before",
         ctx do
      old = upload!(ctx, "ru")
      old = activate!(ctx, old)
      older = behind_the_standard!(ctx, old)
      assert OFT.standard_outdated?("z2", older)

      # Before the click the print uses the copy that is behind.
      assert {:ok, %{id: active_id, locale: "ru"}} = OFT.active_for_print(ctx.schema, "z2", "ru")
      assert active_id == old.id
      assert active_ids(ctx) == [old.id]

      # The one click: the copy of the standard as shipped today in the locale of the copy that
      # is behind, then the retire of that copy with the reason 'back_to_standard'.
      assert {:ok, draft} = OFT.copy_default(ctx.schema, "z2", "ru", @alice, "KZ")

      assert {:ok, retired} =
               OFT.retire(ctx.schema, old.id, %{reason_code: "back_to_standard"}, @alice)

      # The copy that was behind is retired, with the reason of the click.
      assert retired.id == old.id
      assert retired.status == "retired"
      assert retired.reason_code == "back_to_standard"

      # The new row is a draft of the next version of the pair, in the locale of the copy that
      # was behind, and it stores the standard of today.
      assert draft.status == "draft"
      assert draft.form_id == "z2"
      assert draft.locale == "ru"
      assert draft.version_no == old.version_no + 1
      assert draft.standard_version == starter_hex("z2")
      refute OFT.standard_outdated?("z2", draft.standard_version)

      # Nothing is active that was not active before: the pair has no active row, so the print
      # uses the standard layout until the administrator activates the new draft.
      assert active_ids(ctx) == []
      assert OFT.active_for_print(ctx.schema, "z2", "ru") == :none
      assert OFT.own_state(ctx.schema, "z2", "ru") == :none

      # The two calls of the click write their own audit row.
      retired_events =
        for {"document.official_form_template_retired", state} <- audit_rows(ctx), do: state

      assert [%{"reason_code" => "back_to_standard", "version_no" => 1}] = retired_events
    end

    test "Q2 the retired copy keeps its own flag and the new draft is activated by the administrator",
         ctx do
      old = upload!(ctx, "ru")
      old = activate!(ctx, old)
      older = behind_the_standard!(ctx, old)

      {:ok, draft} = OFT.copy_default(ctx.schema, "z2", "ru", @alice, "KZ")
      {:ok, retired} = OFT.retire(ctx.schema, old.id, %{reason_code: "back_to_standard"}, @alice)

      # The retired row keeps its own flag: it is the history of that version.
      assert retired.standard_version == older
      assert OFT.standard_outdated?("z2", retired.standard_version)

      # Nothing is activated silently: the new row waits for the administrator.
      assert OFT.active_for_print(ctx.schema, "z2", "ru") == :none

      {:ok, active} = OFT.activate(ctx.schema, draft.id, %{reason_code: "go_live"}, @alice)
      assert active.status == "active"
      assert {:ok, %{id: active_id}} = OFT.active_for_print(ctx.schema, "z2", "ru")
      assert active_id == draft.id
      assert active_ids(ctx) == [draft.id]
    end
  end
end

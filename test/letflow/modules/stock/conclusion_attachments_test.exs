Code.require_file("stock_fixture.exs", __DIR__)
Code.require_file("documents_fixture.exs", __DIR__)
Code.require_file("posting_fixture.exs", __DIR__)
Code.require_file("../catalog_items/catalog_items_fixture.exs", __DIR__)

defmodule Letflow.Modules.Stock.ConclusionAttachmentsTest do
  @moduledoc """
  T-4908 / BP-STOCK-59, X4 slice X1 (`docs/bp/stock/conclusions-x4-attachment.md` section 5): the
  files kept with a conclusion, through the real router with real tokens on committed tenants.
  The rules of the state of the conclusion, the uniform 404 of another company, the permissions,
  the audit lines and the header of the bytes. `async: false`.
  """

  use Letflow.DataCase, async: false

  import Ecto.Query, only: [from: 2]
  import Plug.Conn

  alias Letflow.Attachments.Link
  alias Letflow.Audit.Entry
  alias Letflow.Identity.User
  alias Letflow.Modules.Stock.Conclusions
  alias Letflow.Repo
  alias Letflow.StockDocsFixture, as: D
  alias Letflow.StockFixture, as: S
  alias Letflow.StockPostingFixture, as: P
  alias Letflow.Support.RoleScopeGrantsFixture, as: RSG

  @moduletag timeout: 300_000
  @moduletag :tmp_dir

  @base "/api/v1/modules/stock"
  @pdf "%PDF-1.4\n1 0 obj\n<<>>\nendobj\ntrailer\n<<>>\n%%EOF\n"
  @unknown "00000000-0000-4000-8000-000000000000"

  setup do
    ctx = P.setup!([:a, :b, :s])
    ctx = Map.merge(ctx, P.tenant_b!(ctx))
    Map.put(ctx, :tok_sk, S.token(ctx, :a, ["STOREKEEPER"], sub: "cn-keeper"))
  end

  # --- the register ------------------------------------------------------------------------------

  defp body(ctx, extra \\ %{}) do
    Map.merge(
      %{
        "number" => "TH-#{System.unique_integer([:positive])}",
        "conclusion_date" => "2026-03-05",
        "kind" => "export",
        "tnved_code" => "8471 30 0000",
        "valid_from" => "2026-03-05",
        "valid_to" => "2027-03-04",
        "items" => [ctx.ma.item]
      },
      extra
    )
  end

  defp draft!(ctx, token \\ nil) do
    D.request(:post, "/conclusions", token || ctx.tok_a, body(ctx)) |> P.status!(201)
  end

  # A conclusion of the other company: its own item, its own token.
  defp draft_b!(ctx) do
    D.request(:post, "/conclusions", ctx.tok_b, body(ctx, %{"items" => [ctx.mb.item]}))
    |> P.status!(201)
  end

  defp register!(ctx, id, token \\ nil),
    do: D.request(:post, "/conclusions/#{id}/register", token || ctx.tok_a, %{}) |> P.status!(200)

  defp cancel!(ctx, id, token \\ nil),
    do:
      D.request(:post, "/conclusions/#{id}/cancel", token || ctx.tok_a, %{"reason" => "typo"})
      |> P.status!(200)

  # --- the files ---------------------------------------------------------------------------------

  defp call(method, path, token, body \\ nil) do
    conn =
      case body do
        nil -> Plug.Test.conn(method, @base <> path)
        body -> Plug.Test.conn(method, @base <> path, body)
      end

    conn
    |> put_req_header("authorization", "Bearer " <> token)
    |> then(&Letflow.Router.call(&1, Letflow.Router.init([])))
  end

  defp json(conn, status) do
    assert conn.status == status, "expected #{status}, got #{conn.status}: #{conn.resp_body}"
    if conn.resp_body == "", do: nil, else: Jason.decode!(conn.resp_body)
  end

  defp reason(conn, status), do: conn |> json(status) |> Map.fetch!("reason")

  defp file!(tmp, bytes, name) do
    path = Path.join(tmp, "f#{System.unique_integer([:positive])}.pdf")
    File.write!(path, bytes)

    %Plug.Upload{path: path, filename: name, content_type: "application/octet-stream"}
  end

  defp upload(ctx, id, tmp, bytes \\ @pdf, name \\ "scan.pdf", token \\ nil) do
    call(:post, "/conclusions/#{id}/attachments", token || ctx.tok_a, %{
      "file" => file!(tmp, bytes, name)
    })
  end

  defp upload!(ctx, id, tmp, bytes \\ @pdf, name \\ "scan.pdf", token \\ nil),
    do: upload(ctx, id, tmp, bytes, name, token) |> json(201)

  defp list(ctx, id, token \\ nil),
    do: call(:get, "/conclusions/#{id}/attachments", token || ctx.tok_a)

  defp list!(ctx, id, token \\ nil), do: list(ctx, id, token) |> json(200)

  defp content(ctx, id, attachment, token \\ nil),
    do: call(:get, "/conclusions/#{id}/attachments/#{attachment}/content", token || ctx.tok_a)

  defp replace(ctx, id, attachment, tmp, bytes \\ @pdf, name \\ "scan.pdf", token \\ nil) do
    call(:put, "/conclusions/#{id}/attachments/#{attachment}", token || ctx.tok_a, %{
      "file" => file!(tmp, bytes, name)
    })
  end

  defp delete(ctx, id, attachment, token \\ nil),
    do: call(:delete, "/conclusions/#{id}/attachments/#{attachment}", token || ctx.tok_a)

  defp links(ctx, id) do
    Repo.all(
      from(l in Link, where: l.owner_kind == "stock_conclusion" and l.owner_id == ^id),
      prefix: ctx.schema
    )
  end

  defp audits(ctx, action) do
    Repo.all(
      from(e in Entry,
        where: e.resource_type == "attachment" and e.action == ^action,
        order_by: e.timestamp
      ),
      prefix: ctx.schema
    )
  end

  # --- the tests ---------------------------------------------------------------------------------

  test "X1-1 a draft takes a file, and the list answers its name, its kind, its size, the day and the who",
       ctx do
    conclusion = draft!(ctx)

    body = upload!(ctx, conclusion["id"], ctx.tmp_dir, @pdf, "authority.pdf")

    assert body["file_name"] == "authority.pdf"
    assert body["content_type"] == "application/pdf"
    assert body["byte_size"] == byte_size(@pdf)
    assert body["is_main"] == true

    listed = list!(ctx, conclusion["id"])
    assert listed["state"] == "draft"
    assert listed["can_write"] == true
    assert listed["limits"]["max_files"] == 5
    assert listed["limits"]["max_bytes"] == 10 * 1_048_576

    assert [file] = listed["attachments"]
    assert file["id"] == body["id"]
    assert file["file_name"] == "authority.pdf"
    assert file["content_type"] == "application/pdf"
    assert file["byte_size"] == byte_size(@pdf)
    assert file["uploaded_by_label"]
    assert file["inserted_at"]
  end

  test "X1-2 the bytes are served with their own type, nosniff, inline and the private cache",
       ctx do
    conclusion = draft!(ctx)
    file = upload!(ctx, conclusion["id"], ctx.tmp_dir)

    conn = content(ctx, conclusion["id"], file["id"])

    assert conn.status == 200
    assert conn.resp_body == @pdf
    assert get_resp_header(conn, "content-type") == ["application/pdf"]
    assert get_resp_header(conn, "x-content-type-options") == ["nosniff"]
    assert get_resp_header(conn, "cache-control") == ["private, max-age=86400"]
    assert [disposition] = get_resp_header(conn, "content-disposition")
    assert disposition =~ "inline"
    assert disposition =~ "scan.pdf"
  end

  test "X1-3 a draft takes a replace and a delete, and both write their audit lines", ctx do
    conclusion = draft!(ctx)
    file = upload!(ctx, conclusion["id"], ctx.tmp_dir)

    replaced =
      replace(ctx, conclusion["id"], file["id"], ctx.tmp_dir, @pdf <> "second", "other.pdf")

    body = json(replaced, 200)

    assert body["file_name"] == "other.pdf"
    assert body["id"] != file["id"]

    assert delete(ctx, conclusion["id"], body["id"]).status == 204

    assert list!(ctx, conclusion["id"])["attachments"] == []

    # One line for the add, one for the replace (the new file added, the old one removed) and
    # one for the delete.
    assert length(audits(ctx, "attachment.added")) == 2
    assert length(audits(ctx, "attachment.removed")) == 2
  end

  test "X1-4 the same bytes twice are not an error: the file that is already there is kept",
       ctx do
    conclusion = draft!(ctx)
    file = upload!(ctx, conclusion["id"], ctx.tmp_dir)

    again = upload(ctx, conclusion["id"], ctx.tmp_dir)
    body = json(again, 200)

    assert body["id"] == file["id"]
    assert [only] = list!(ctx, conclusion["id"])["attachments"]
    assert only["id"] == file["id"]
  end

  test "X1-5 a registered conclusion takes a new file, but never a replaced or a deleted one",
       ctx do
    conclusion = draft!(ctx)
    register!(ctx, conclusion["id"])

    file = upload!(ctx, conclusion["id"], ctx.tmp_dir, @pdf, "late.pdf")

    replaced = replace(ctx, conclusion["id"], file["id"], ctx.tmp_dir)
    assert reason(replaced, 409) == "conclusion_registered"

    removed = delete(ctx, conclusion["id"], file["id"])
    assert reason(removed, 409) == "conclusion_registered"

    assert [only] = list!(ctx, conclusion["id"])["attachments"]
    assert only["id"] == file["id"]
  end

  test "X1-6 a cancelled conclusion takes nothing", ctx do
    conclusion = draft!(ctx)
    register!(ctx, conclusion["id"])
    cancel!(ctx, conclusion["id"])

    added = upload(ctx, conclusion["id"], ctx.tmp_dir)
    assert reason(added, 409) == "conclusion_cancelled"

    assert list(ctx, conclusion["id"]).status == 200
    assert list!(ctx, conclusion["id"])["state"] == "cancelled"
  end

  test "X1-7 a conclusion of another company is the same 404 as an unknown one", ctx do
    mine = draft!(ctx)
    theirs = draft_b!(ctx)

    unknown = list(ctx, @unknown)
    foreign = list(ctx, theirs["id"])

    assert unknown.status == 404
    assert foreign.status == 404
    assert strip(unknown) == strip(foreign)

    assert upload(ctx, theirs["id"], ctx.tmp_dir).status == 404
    assert delete(ctx, theirs["id"], @unknown).status == 404
    assert list(ctx, theirs["id"], ctx.tok_b).status == 200

    assert list!(ctx, mine["id"], ctx.tok_a)["attachments"] == []
    assert links(ctx, theirs["id"]) == []
  end

  test "X1-8 a file of another conclusion is the same 404 as an unknown one", ctx do
    one = draft!(ctx)
    two = draft!(ctx)
    file = upload!(ctx, one["id"], ctx.tmp_dir)

    unknown = content(ctx, two["id"], @unknown)
    foreign = content(ctx, two["id"], file["id"])

    assert unknown.status == 404
    assert foreign.status == 404
    assert strip(unknown) == strip(foreign)
  end

  test "X1-9 a role without StockRead is refused 403", ctx do
    conclusion = draft!(ctx)
    reader = S.token(ctx, :a, ["TENANT_AUDITOR"], sub: "cn-auditor")

    conn = list(ctx, conclusion["id"], reader)
    assert conn.status == 403
  end

  test "X1-10 a reader scoped to an org unit gets the same answer as the register", ctx do
    conclusion = draft!(ctx)
    scoped = scoped_storekeeper(ctx)

    register_answer = D.request(:get, "/conclusions/#{conclusion["id"]}", scoped)
    files_answer = list(ctx, conclusion["id"], scoped)

    assert files_answer.status == register_answer.status
    assert files_answer.status == 404
  end

  test "X1-11 a file that is not a PDF and a file over the cap are refused", ctx do
    conclusion = draft!(ctx)

    text = upload(ctx, conclusion["id"], ctx.tmp_dir, "I am a text file", "scan.pdf")
    assert reason(text, 422) == "document_type_not_allowed"

    big =
      upload(
        ctx,
        conclusion["id"],
        ctx.tmp_dir,
        "%PDF-" <> :binary.copy("a", 10_485_760),
        "big.pdf"
      )

    assert reason(big, 422) == "document_too_large"

    assert list!(ctx, conclusion["id"])["attachments"] == []
  end

  test "X1-12 a draft that is deleted takes its files with it", ctx do
    conclusion = draft!(ctx)
    upload!(ctx, conclusion["id"], ctx.tmp_dir)

    assert [_file] = links(ctx, conclusion["id"])

    D.request(:delete, "/conclusions/#{conclusion["id"]}", ctx.tok_a) |> P.status!(204)

    assert links(ctx, conclusion["id"]) == []
    assert list(ctx, conclusion["id"]).status == 404
  end

  test "X1-13 the cap of five files per conclusion holds", ctx do
    conclusion = draft!(ctx)

    Enum.each(1..5, fn n ->
      upload!(ctx, conclusion["id"], ctx.tmp_dir, @pdf <> "page#{n}", "page#{n}.pdf")
    end)

    sixth = upload(ctx, conclusion["id"], ctx.tmp_dir, @pdf <> "page6", "page6.pdf")
    assert reason(sixth, 422) == "owner_cap_reached"
  end

  # --- helpers -----------------------------------------------------------------------------------

  # The body of a refusal without the trace id (which is different in every answer).
  defp strip(conn) do
    case Jason.decode(conn.resp_body) do
      {:ok, body} when is_map(body) -> Map.drop(body, ["trace_id"])
      _other -> conn.resp_body
    end
  end

  # A storekeeper whose grant is scoped to one org unit: the reader of the register is refused
  # the same way the scope rules of the module say.
  defp scoped_storekeeper(ctx) do
    token = S.token(ctx, :a, ["STOREKEEPER"], sub: "sk-scoped-attachments")
    D.request(:get, "/documents", token) |> P.status!(200)

    user =
      Repo.one!(from(u in User, where: u.username == "sk-scoped-attachments"), prefix: ctx.schema)

    _ = RSG.raw_delete_rows!(ctx.schema, RSG.group_of!(ctx.schema, "STOREKEEPER"), "STOREKEEPER")
    :ok = RSG.raw_user_row!(ctx.schema, user.id, "STOREKEEPER", ctx.ma.unit)

    token
  end

  # T-5451 (audit finding 27, Letflow.Modules.Stock.ConclusionAttachments): the state changes after
  # the request's first, unlocked read. The change is made from a query telemetry handler, which
  # runs in the request's own process before its write transaction.
  defp on_first_query(match, fun) do
    handler = "t5451-#{System.unique_integer([:positive])}"
    me = self()

    :telemetry.attach(
      handler,
      [:letflow, :repo, :query],
      fn _event, _measurements, meta, _config ->
        if self() == me and match.(meta) and Process.put({handler, :fired}, true) == nil do
          fun.()
          send(me, :state_changed)
        end
      end,
      nil
    )

    on_exit(fn -> :telemetry.detach(handler) end)
  end

  defp register_directly(ctx, id),
    do: {:ok, _} = Conclusions.register(ctx.schema, id, %{}, Ecto.UUID.generate())

  test "X1-14 a registration that lands during a delete refuses it", %{tmp_dir: tmp} = ctx do
    id = draft!(ctx)["id"]
    file = upload!(ctx, id, tmp)
    on_first_query(&(&1.source == "attachment_links"), fn -> register_directly(ctx, id) end)

    assert delete(ctx, id, file["id"]) |> reason(409) == "conclusion_registered"
    assert_received :state_changed
    assert [_kept] = links(ctx, id)
  end

  test "X1-15 a registration that lands during a replace refuses it", %{tmp_dir: tmp} = ctx do
    id = draft!(ctx)["id"]
    file = upload!(ctx, id, tmp)
    on_first_query(&(&1.query =~ "upload_events"), fn -> register_directly(ctx, id) end)

    other = @pdf <> "% changed\n"
    assert replace(ctx, id, file["id"], tmp, other) |> reason(409) == "conclusion_registered"
    assert_received :state_changed
    assert [link] = links(ctx, id)
    assert link.id == file["id"]
  end

  test "X1-16 a cancellation that lands during an upload refuses it", %{tmp_dir: tmp} = ctx do
    id = draft!(ctx)["id"]
    register_directly(ctx, id)

    on_first_query(&(&1.query =~ "upload_events"), fn ->
      {:ok, _} = Conclusions.cancel(ctx.schema, id, %{"reason" => "typo"}, Ecto.UUID.generate())
    end)

    assert upload(ctx, id, tmp) |> reason(409) == "conclusion_cancelled"
    assert_received :state_changed
    assert links(ctx, id) == []
  end
end

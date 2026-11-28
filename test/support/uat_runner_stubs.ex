defmodule Letflow.Test.UatRunnerStubs do
  @moduledoc """
  T-2979 test-only servers that let the REAL UAT runner (`scripts/uat/runner.py`) play a scenario file
  against the real router on a loopback port: the API (`__MODULE__.Api`, the router plus `/health` and
  the tenant header of the platform administrator's API token) and, in `__MODULE__.Outside`, the two
  outside systems the runner talks to: the mail trap (`/api/v1/search`, `/api/v1/message/:id`) and the
  identity provider's first sign-in pages (sign-in, forced password change, code, token, refresh).
  Nothing here is product code.
  """

  defp start!(plug) do
    {:ok, server} = Bandit.start_link(plug: plug, port: 0, ip: :loopback, startup_log: false)
    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)
    "http://127.0.0.1:#{port}"
  end

  @doc "The router on a loopback port; `admin_token` requests get the `slug` tenant header."
  def start_api!(admin_token, slug), do: start!({__MODULE__.Api, {admin_token, slug}})

  @doc """
  The mail trap and the identity provider. `token_for.(realm, username)` makes the access token.
  Returns the base URL and the Agent that holds the mails (`deliver/2`) and what the pages saw.
  """
  def start_outside!(token_for) do
    {:ok, agent} = Agent.start_link(fn -> %{mails: [], grants: []} end)
    %{url: start!({__MODULE__.Outside, {agent, token_for}}), agent: agent}
  end

  @doc "Puts a sent mail into the trap."
  def deliver(%{agent: agent}, %{to: to, subject: subject, body: body}) do
    Agent.update(agent, fn state ->
      mail = %{id: "m#{length(state.mails) + 1}", to: to, subject: subject, body: body}
      %{state | mails: [mail | state.mails]}
    end)
  end

  @doc "The grant types the token endpoint answered, oldest first."
  def grants(%{agent: agent}), do: agent |> Agent.get(& &1.grants) |> Enum.reverse()

  defmodule Api do
    @moduledoc false
    @behaviour Plug
    import Plug.Conn

    @impl true
    def init(opts), do: opts

    @impl true
    def call(%{request_path: "/health"} = conn, _opts),
      do: send_resp(conn, 200, ~s({"status":"ok","sha":"0000000"}))

    def call(%{request_path: "/"} = conn, _opts), do: send_resp(conn, 200, "")

    def call(conn, {admin_token, slug}) do
      conn =
        if get_req_header(conn, "authorization") == ["Bearer " <> admin_token],
          do: put_req_header(conn, "x-tenant-slug", slug),
          else: conn

      Letflow.Router.call(conn, Letflow.Router.init([]))
    end
  end

  defmodule Outside do
    @moduledoc false
    @behaviour Plug
    import Plug.Conn

    @impl true
    def init(opts), do: opts

    @impl true
    def call(conn, {agent, token_for}) do
      conn = fetch_query_params(conn)

      case conn.path_info do
        ["api", "v1", "search"] ->
          search(conn, agent)

        ["api", "v1", "message", id] ->
          mail = agent |> Agent.get(& &1.mails) |> Enum.find(&(&1.id == id))

          json(conn, %{
            "ID" => id,
            "Subject" => mail.subject,
            "To" => [%{"Address" => mail.to}],
            "Text" => mail.body
          })

        ["realms", realm, "protocol", "openid-connect", "auth"] ->
          page(conn, realm, "sign-in", "login")

        ["realms", realm, "protocol", "openid-connect", "token"] ->
          token(conn, agent, token_for, realm)

        ["pages", realm, redirect, "login"] ->
          {:ok, raw, conn} = read_body(conn)
          username = URI.decode_query(raw)["username"]
          page(conn, realm, "password-new", "change/" <> URI.encode_www_form(username), redirect)

        ["pages", _realm, redirect, "change", username] ->
          email = URI.decode_www_form(username)
          location = Base.url_decode64!(redirect) <> "?code=" <> URI.encode_www_form(email)
          conn |> put_resp_header("location", location) |> send_resp(302, "")

        _other ->
          send_resp(conn, 404, "")
      end
    end

    defp search(conn, agent) do
      "to:" <> to = conn.query_params["query"]

      messages =
        for mail <- Agent.get(agent, & &1.mails), mail.to == to do
          %{"ID" => mail.id, "Subject" => mail.subject, "To" => [%{"Address" => mail.to}]}
        end

      json(conn, %{"messages" => messages})
    end

    defp page(conn, realm, kind, step, redirect \\ nil) do
      redirect = redirect || Base.url_encode64(conn.query_params["redirect_uri"])
      action = "/pages/#{realm}/#{redirect}/#{step}"

      conn
      |> put_resp_content_type("text/html")
      |> send_resp(200, ~s(<form id="#{kind}" action="#{action}" method="post"></form>))
    end

    defp token(conn, agent, token_for, realm) do
      {:ok, raw, conn} = read_body(conn)
      form = URI.decode_query(raw)
      username = form["code"] || form["refresh_token"]
      Agent.update(agent, &%{&1 | grants: [form["grant_type"] | &1.grants]})

      json(conn, %{
        "access_token" => token_for.(realm, username),
        "refresh_token" => username
      })
    end

    defp json(conn, body) do
      conn
      |> put_resp_content_type("application/json")
      |> send_resp(200, Jason.encode!(body))
    end
  end
end

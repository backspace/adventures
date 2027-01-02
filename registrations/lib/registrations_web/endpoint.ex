defmodule RegistrationsWeb.Endpoint do
  use Sentry.PlugCapture
  use Phoenix.Endpoint, otp_app: :registrations

  socket("/socket", RegistrationsWeb.UserSocket, websocket: true)

  # Serve at "/" the static files from "priv/static" directory.
  #
  # You should set gzip to true if you are running phoenix.digest
  # when deploying your static files in production.
  plug(Plug.Static,
    at: "/",
    from: :registrations,
    gzip: false,
    only: ~w(css fonts images js favicon.ico robots.txt .well-known),
    headers: %{"Access-Control-Allow-Origin" => "*", "X-Jorts" => "Jants"}
  )

  # Code reloading can be explicitly enabled under the
  # :code_reloader configuration of your endpoint.
  if code_reloading? do
    socket("/phoenix/live_reload/socket", Phoenix.LiveReloader.Socket)
    plug(Phoenix.LiveReloader)
    plug(Phoenix.CodeReloader)
  end

  # HSTS. We deliberately don't use `force_ssl` (it 301-redirected WebSocket
  # upgrade handshakes into oblivion — see config/prod.exs), so set the header
  # ourselves. Only when the edge proxy tells us the original request was https,
  # which mirrors Plug.SSL's old behaviour and keeps local http dev untouched.
  plug(:hsts)

  plug(Plug.RequestId)
  plug Plug.Telemetry, event_prefix: [:phoenix, :endpoint]
  plug(Plug.Logger)

  plug(Plug.Parsers,
    parsers: [:urlencoded, {:multipart, length: 16_000_000}, :json],
    pass: ["*/*"],
    json_decoder: Jason
  )

  plug(Sentry.PlugContext)

  plug(Plug.MethodOverride)
  plug(Plug.Head)

  plug(:session)

  plug(RegistrationsWeb.Router)

  # The cookie name is read per request, not at compile time, so a dev build
  # compiled without bin/dev-instance's DEV_DATABASE still starts under it.
  defp session(conn, _opts) do
    opts =
      Plug.Session.init(
        store: :cookie,
        key: Application.get_env(:registrations, :session_key, "_registrations_key"),
        signing_salt: "dBMzbbb9",
        max_age: 60 * 60 * 24 * 365
      )

    Plug.Session.call(conn, opts)
  end

  defp hsts(conn, _opts) do
    case Plug.Conn.get_req_header(conn, "x-forwarded-proto") do
      ["https" | _] ->
        Plug.Conn.put_resp_header(
          conn,
          "strict-transport-security",
          "max-age=31536000; includeSubDomains"
        )

      _ ->
        conn
    end
  end
end

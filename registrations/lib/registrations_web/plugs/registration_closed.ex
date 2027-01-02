defmodule RegistrationsWeb.Plugs.RegistrationClosed do
  @moduledoc """
  Hard-closes new self-service registration and the public contact forms, per
  `Registrations.SiteSettings` (the admin page at /site-settings).

  When registration is closed, blocks:

    * `GET  /registration/new`    — the web sign-up form
    * `POST /registration`        — the web sign-up submit
    * `POST /powapi/registration` — the app sign-up

  OAuth sign-ups are refused separately, in
  `RegistrationsWeb.PowAssent.UserIdentities.create_user/3`.

  When questions are closed, blocks:

    * `POST /questions` — the "ask a question" form
    * `POST /waitlist`  — the placeholder page's waitlist form

  Everything else stays open: invitations (the pre-scheduled path), login,
  password reset, and detail edits (`GET/PATCH /registration/edit`).

  Matches on `path_info`, which the router also routes on, so variants such as
  a trailing slash can't route past the check. Only blocked paths read the
  settings, so other requests cost nothing.

  This is the *real* close. `registration_late` is a separate, softer switch
  that only shows a banner (see register_or_accept_invitation.html.eex) without
  blocking anything.
  """
  import Phoenix.Controller, only: [put_flash: 3, redirect: 2, json: 2]
  import Plug.Conn

  alias Registrations.SiteSettings

  def init(opts), do: opts

  def call(conn, _opts) do
    case blocked_by(conn) do
      :registration ->
        if SiteSettings.current().registration_closed, do: block(conn, "Registration is closed."), else: conn

      :questions ->
        if SiteSettings.current().questions_closed, do: block(conn, "Questions are closed."), else: conn

      nil ->
        conn
    end
  end

  defp blocked_by(%Plug.Conn{method: "GET", path_info: ["registration", "new"]}), do: :registration
  defp blocked_by(%Plug.Conn{method: "POST", path_info: ["registration"]}), do: :registration
  defp blocked_by(%Plug.Conn{method: "POST", path_info: ["powapi", "registration"]}), do: :registration
  defp blocked_by(%Plug.Conn{method: "POST", path_info: ["questions"]}), do: :questions
  defp blocked_by(%Plug.Conn{method: "POST", path_info: ["waitlist"]}), do: :questions
  defp blocked_by(_conn), do: nil

  defp block(%Plug.Conn{path_info: ["powapi" | _]} = conn, message) do
    conn
    |> put_status(:forbidden)
    |> json(%{error: %{code: "registration_closed", message: message}})
    |> halt()
  end

  defp block(conn, message) do
    conn
    |> put_flash(:error, message)
    |> redirect(to: "/")
    |> halt()
  end
end

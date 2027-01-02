defmodule RegistrationsWeb.SiteSettingsController do
  use RegistrationsWeb, :controller

  alias Registrations.SiteSettings

  plug RegistrationsWeb.Plugs.Admin

  def edit(conn, _params) do
    settings = SiteSettings.current()
    render(conn, "edit.html", changeset: SiteSettings.changeset(settings, %{}))
  end

  def update(conn, %{"site_settings" => attrs}) do
    case SiteSettings.update(SiteSettings.current(), attrs) do
      {:ok, _settings} ->
        conn
        |> put_flash(:info, "Site settings updated.")
        |> redirect(to: Routes.site_settings_path(conn, :edit))

      {:error, changeset} ->
        render(conn, "edit.html", changeset: changeset)
    end
  end
end

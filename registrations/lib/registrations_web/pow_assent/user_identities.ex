defmodule RegistrationsWeb.PowAssent.UserIdentities do
  @moduledoc false
  use PowAssent.Ecto.UserIdentities.Context,
    repo: Registrations.Repo,
    user: RegistrationsWeb.User

  # Only reached for a provider identity with no account yet, so returning
  # users keep signing in with OAuth while registration is closed.
  def create_user(user_identity_params, user_params, user_id_params) do
    if Registrations.SiteSettings.current().registration_closed do
      {:error, :registration_closed}
    else
      do_create_user(user_identity_params, user_params, user_id_params)
    end
  end

  defp do_create_user(user_identity_params, user_params, user_id_params) do
    case pow_assent_create_user(user_identity_params, user_params, user_id_params) do
      {:ok, user} ->
        Registrations.Mailer.user_created(user)
        {:ok, user}

      {:error, changeset} ->
        {:error, changeset}
    end
  end
end

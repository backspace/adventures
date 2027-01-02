defmodule Registrations.Repo.Migrations.CreateSiteSettings do
  @moduledoc false
  use Ecto.Migration

  def up do
    create table(:site_settings) do
      add(:placeholder, :boolean, null: false, default: false)
      add(:registration_late, :boolean, null: false, default: false)
      add(:registration_closed, :boolean, null: false, default: false)
      add(:request_confirmation, :boolean, null: false, default: false)
      add(:questions_closed, :boolean, null: false, default: false)

      timestamps()
    end

    flush()

    # These switches used to be env vars read at boot. Carry over whatever the
    # deployment has set so it behaves the same after this deploy; the vars
    # are no longer read and can be removed afterwards. REGISTRATION_CLOSED
    # also closed the question form, so it closes questions here too.
    # REGISTRATION_WARNING isn't carried over: it warned that registration
    # was closing soon, which registration_late doesn't mean.
    settings = [
      placeholder: env?("PLACEHOLDER"),
      registration_closed: env?("REGISTRATION_CLOSED"),
      request_confirmation: env?("REQUEST_CONFIRMATION"),
      questions_closed: env?("REGISTRATION_CLOSED")
    ]

    if Enum.any?(settings, fn {_, on} -> on end) do
      now = NaiveDateTime.truncate(NaiveDateTime.utc_now(), :second)
      repo().insert_all("site_settings", [settings ++ [inserted_at: now, updated_at: now]])
    end
  end

  def down do
    drop(table(:site_settings))
  end

  defp env?(name), do: System.get_env(name) == "true"
end

defmodule Registrations.Repo.Migrations.AddLastAppOpenAtToUsers do
  @moduledoc false
  use Ecto.Migration

  def change do
    alter table(:users) do
      add(:last_app_open_at, :utc_datetime)
    end
  end
end

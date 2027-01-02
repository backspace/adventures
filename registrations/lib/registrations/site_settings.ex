defmodule Registrations.SiteSettings do
  @moduledoc """
  Per-deployment switches an admin can flip at /site-settings without a
  restart or redeploy. There is one logical row; with none, every switch is
  off, so the site is open and shows no placeholder.

    * `placeholder` — unauthenticated visitors see the placeholder page.
    * `registration_late` — a soft close: the sign-up and invitation pages
      say registration is closed but people may continue, and the details page
      warns that changes may be too late. Blocks nothing.
    * `registration_closed` — new self sign-ups are truly blocked (see
      `Plugs.RegistrationClosed` and the OAuth `create_user`). Invitations,
      login, password reset, and detail edits stay open.
    * `request_confirmation` — the details form shows and requires
      "Are you attending?".
    * `questions_closed` — hides and refuses the question and waitlist forms.
  """
  use Ecto.Schema

  import Ecto.Changeset
  import Ecto.Query

  alias Registrations.Repo

  @fields [:placeholder, :registration_late, :registration_closed, :request_confirmation, :questions_closed]

  schema "site_settings" do
    field(:placeholder, :boolean, default: false)
    field(:registration_late, :boolean, default: false)
    field(:registration_closed, :boolean, default: false)
    field(:request_confirmation, :boolean, default: false)
    field(:questions_closed, :boolean, default: false)

    timestamps()
  end

  def changeset(settings, attrs) do
    cast(settings, attrs, @fields)
  end

  @doc "The settings row, or unsaved defaults when there is none yet."
  def current do
    Repo.one(from(s in __MODULE__, order_by: [asc: s.id], limit: 1)) || %__MODULE__{}
  end

  def update(%__MODULE__{} = settings, attrs) do
    settings |> changeset(attrs) |> Repo.insert_or_update()
  end
end

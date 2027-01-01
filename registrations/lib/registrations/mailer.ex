defmodule Registrations.Mailer do
  @moduledoc false
  use Pow.Phoenix.Mailer
  use Swoosh.Mailer, otp_app: :registrations

  import Ecto.Query, only: [from: 2]
  import RegistrationsWeb.SharedHelpers
  import Swoosh.Email

  require Logger

  @from "b@events.chromatin.ca"

  @impl true
  def cast(%{user: user, subject: subject, text: text, html: html}) do
    %Swoosh.Email{}
    |> to({"", user.email})
    |> Swoosh.Email.from(adventure_from())
    |> subject("[#{phrase("email_title")}] #{subject}")
    |> html_body(html)
    |> text_body(text)
  end

  @impl true
  def process(email) do
    # An asynchronous process should be used here to prevent enumeration
    # attacks. Synchronous e-mail delivery can reveal whether a user already
    # exists in the system or not.

    Task.start(fn ->
      email
      |> deliver()
      |> log_warnings()
    end)

    :ok
  end

  def user_created(user) do
    messages =
      Registrations.Repo.all(
        Ecto.Query.from(m in RegistrationsWeb.Message,
          where: m.ready == true,
          select: m,
          order_by: :postmarked_at
        )
      )

    unless Enum.empty?(messages) do
      send_backlog(messages, user)
    end

    send_welcome_email(user.email)
    send_registration(user)
  end

  def send_welcome_email(email) do
    new()
    |> to(email)
    |> Swoosh.Email.from(adventure_from())
    |> subject("[#{phrase("email_title")}] Welcome!")
    |> html_body(welcome_html())
    |> text_body(welcome_text())
    |> deliver()
    |> log_warnings()
  end

  def send_question(attributes) do
    new()
    |> to(adventure_from())
    |> Swoosh.Email.from(adventure_from())
    |> subject(
      "[#{phrase("email_title")}] Question from #{attributes["name"]} <#{attributes["email"]}>: #{attributes["subject"]}"
    )
    |> text_body(attributes["question"] <> host_footer())
    |> deliver()
    |> log_warnings()
  end

  def waitlist_email(email, question) do
    new()
    |> to(adventure_from())
    |> Swoosh.Email.from(adventure_from())
    |> subject("[#{phrase("email_title")}] Waitlist submission from #{email}")
    |> text_body("Email: #{email}\nQuestion: #{question}" <> host_footer())
    |> deliver()
    |> log_warnings()
  end

  def send_user_changes(user, changes) do
    new()
    |> to(adventure_from())
    |> Swoosh.Email.from(adventure_from())
    |> subject(
      "[#{phrase("email_title")}] #{user.email} details changed: #{Enum.join(Enum.sort(Map.keys(changes)), ", ")}"
    )
    |> text_body(inspect(Enum.sort_by(changes, fn {k, _v} -> k end)) <> host_footer())
    |> deliver()
    |> log_warnings()
  end

  def send_user_deletion(user) do
    new()
    |> to(adventure_from())
    |> Swoosh.Email.from(adventure_from())
    |> subject("[#{phrase("email_title")}] #{user.email} deleted their account")
    |> text_body(inspect(user) <> host_footer())
    |> deliver()
    |> log_warnings()
  end

  @spec send_registration(atom() | %{:email => any(), optional(any()) => any()}) ::
          {:error, any()} | {:ok, any()}
  def send_registration(user) do
    new()
    |> to(adventure_from())
    |> Swoosh.Email.from(adventure_from())
    |> subject("[#{phrase("email_title")}] #{user.email} registered")
    |> text_body("Registered." <> host_footer())
    |> deliver()
    |> log_warnings()
  end

  # Admin notification the first time a registered user opens the app —
  # most register on the site first, so this is the signal that they've
  # installed and launched it (useful for pre-event triage).
  def app_first_opened(user) do
    new()
    |> to(adventure_from())
    |> Swoosh.Email.from(adventure_from())
    |> subject("[#{phrase("email_title")}] #{user.email} opened the app for the first time")
    |> text_body("A registered user opened the app for the first time." <> host_footer())
    |> deliver()
    |> log_warnings()
  end

  defp host_footer do
    "\n\nHost: #{System.get_env("PHX_HOST") || "(unset)"}"
  end

  def send_message(message, user, relationships, team) do
    new()
    |> to(user.email)
    |> Swoosh.Email.from(message_from(message.from_name, message.from_address))
    |> subject("[#{phrase("email_title")}] #{message.subject}")
    |> text_body(message_text(message, user, relationships, team))
    |> html_body(message_html(message, user, relationships, team))
    |> deliver()
    |> log_warnings()
  end

  def send_backlog(messages, user) do
    subject =
      case length(messages) do
        1 -> "Message sent before you registered"
        _ -> "Messages sent before you registered"
      end

    new()
    |> to(user.email)
    |> Swoosh.Email.from(adventure_from())
    |> subject("[#{phrase("email_title")}] #{subject}")
    |> text_body(backlog_text(messages))
    |> html_body(backlog_html(messages))
    |> deliver()
    |> log_warnings()
  end

  defp welcome_html do
    RegistrationsWeb.EmailView
    |> Phoenix.View.render_to_string(
      "#{adventure()}-welcome.html",
      %{
        layout: email_layout()
      }
    )
    |> Premailex.to_inline_css()
  end

  defp welcome_text do
    Premailex.to_text(welcome_html())
  end

  defp message_html(message, user, relationships, team) do
    RegistrationsWeb.MessageView
    |> Phoenix.View.render_to_string("preview.html", %{
      message: message,
      user: user,
      relationships: relationships,
      team: team,
      layout: email_layout()
    })
    |> Premailex.to_inline_css()
  end

  defp message_text(message, user, relationships, team) do
    Premailex.to_text(message_html(message, user, relationships, team))
  end

  defp backlog_html(messages) do
    RegistrationsWeb.MessageView
    |> Phoenix.View.render_to_string("backlog.html", %{
      messages: messages,
      layout: email_layout()
    })
    |> Premailex.to_inline_css()
  end

  defp backlog_text(messages) do
    Premailex.to_text(backlog_html(messages))
  end

  defp email_layout do
    {RegistrationsWeb.EmailView, "#{adventure()}-layout.html"}
  end

  defp message_from(from_name, from_address) do
    case from_address do
      "" -> @from
      nil -> @from
      _ -> {from_name, from_address}
    end
  end

  defp adventure_from do
    case RegistrationsWeb.SharedHelpers.adventure() do
      "unmnemonic-devices" -> "knut@chromatin.ca"
      "waydowntown" -> "mdrysdale@waydown.town"
      "landgrab" -> {"Sabuk’s assistant", "assistant@chromatin.ca"}
      _ -> @from
    end
  end

  def message_from_string(message) do
    case message.from_address do
      "" -> nil
      nil -> nil
      _ -> "From: #{message.from_name} <#{message.from_address}>"
    end
  end

  defp log_warnings({:error, reason}) do
    Logger.warning("Mailer backend failed with: #{inspect(reason)}")
  end

  defp log_warnings({:ok, response}), do: {:ok, response}
end

defmodule RegistrationsWeb.PageController do
  use RegistrationsWeb, :controller

  require Logger

  def index(conn, _params) do
    settings = Registrations.SiteSettings.current()

    placeholder =
      case {conn.query_params["placeholder"], settings.placeholder, RegistrationsWeb.Session.logged_in?(conn)} do
        {"true", _, _} ->
          true

        {"false", _, _} ->
          false

        {_, true, true} ->
          false

        {_, true, _} ->
          true

        {_, false, _} ->
          false
      end

    questions_closed = settings.questions_closed

    # The waitlist form only makes sense while the placeholder is showing,
    # and it is a contact form, so closing questions hides it too.
    hide_waitlist = !placeholder or questions_closed

    adventure_name = Application.get_env(:registrations, :adventure)

    # Admin-authored HTML for the LANDGRAB page (below the Sabuk line). Only
    # fetched for landgrab — other adventures have no `landgrab.events` table.
    homepage_html =
      if adventure_name == "landgrab" do
        case Registrations.Landgrab.Events.current() do
          %{homepage_html: html} -> html
          _ -> nil
        end
      end

    render(conn, "#{adventure_name}.html",
      placeholder: placeholder,
      hide_waitlist: hide_waitlist,
      questions_closed: questions_closed,
      homepage_html: homepage_html
    )
  end

  # Renders a square page consumed by `mix landgrab.assets` to generate
  # the app icon. Layout is suppressed so nothing but the icon mark
  # itself paints; the snapshot runs at 1024×1024 viewport.
  def icon(conn, _params) do
    adventure_name = Application.get_env(:registrations, :adventure)
    render(conn, "#{adventure_name}-icon.html", layout: false)
  end

  def questions(conn, %{"question" => question_params}) do
    Registrations.Mailer.send_question(question_params)

    conn
    |> put_flash(:info, "Your question has been submitted.")
    |> redirect(to: "/")
  end

  def waitlist(conn, %{"waitlist" => waitlist_params}) do
    spam_strings = Application.get_env(:registrations, :spam_strings, [])

    email = waitlist_params["email"]
    question = waitlist_params["question"]

    flash_message =
      if EmailChecker.Check.Format.valid?(email) do
        if contains_spam?(email, question, spam_strings) do
          Sentry.capture_message("Spam submission",
            level: :warning,
            extra: %{email: email, question: question}
          )
        else
          Registrations.Mailer.waitlist_email(email, question)
        end

        "we’ll let you know when registration opens"
      else
        "was that an email address?"
      end

    conn
    |> put_flash(:info, flash_message)
    |> redirect(to: Routes.page_path(conn, :index))
  end

  defp contains_spam?(email, question, spam_strings) do
    Enum.any?(spam_strings, fn spam_string ->
      String.contains?(String.downcase(email), String.downcase(spam_string)) ||
        String.contains?(String.downcase(question), String.downcase(spam_string))
    end)
  end
end

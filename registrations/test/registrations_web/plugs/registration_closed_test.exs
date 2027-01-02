defmodule RegistrationsWeb.Plugs.RegistrationClosedTest do
  @moduledoc """
  The real close: when site settings close registration or questions, the
  matching endpoints refuse submissions. The separate `registration_late`
  switch only banners and is not exercised here.
  """
  use RegistrationsWeb.ConnCase

  alias Registrations.Repo
  alias RegistrationsWeb.User

  setup do
    # The site layout renders adventure-specific copy, so the register page
    # needs an adventure configured to render.
    Registrations.ApplicationEnvHelpers.put_application_env_for_test(
      :registrations,
      :adventure,
      "clandestine-rendezvous"
    )

    :ok
  end

  describe "when an admin closes registration in site settings" do
    setup do
      {:ok, _} = Registrations.SiteSettings.update(%Registrations.SiteSettings{}, %{registration_closed: true})
      :ok
    end

    test "web and app sign-ups are refused", %{conn: conn} do
      before = Repo.aggregate(User, :count)

      assert redirected_to(get(conn, "/registration/new")) == "/"

      assert redirected_to(
               post(conn, "/registration", %{
                 "user" => %{
                   "email" => "spam@example.com",
                   "password" => "password1234",
                   "password_confirmation" => "password1234"
                 }
               })
             ) == "/"

      api_conn =
        build_conn()
        |> put_req_header("accept", "application/json")
        |> post("/powapi/registration", %{
          "user" => %{"email" => "spam2@example.com", "password" => "password1234"}
        })

      assert api_conn.status == 403
      assert Repo.aggregate(User, :count) == before
    end

    test "a trailing slash does not get past the check", %{conn: conn} do
      before = Repo.aggregate(User, :count)

      post(conn, "/registration/", %{
        "user" => %{
          "email" => "spam@example.com",
          "password" => "password1234",
          "password_confirmation" => "password1234"
        }
      })

      assert Repo.aggregate(User, :count) == before
    end

    test "OAuth sign-ups create no account" do
      before = Repo.aggregate(User, :count)

      assert {:error, :registration_closed} =
               RegistrationsWeb.PowAssent.UserIdentities.create_user(
                 %{"provider" => "google", "uid" => "spam-uid"},
                 %{"email" => "oauth-spam@example.com"},
                 nil
               )

      assert Repo.aggregate(User, :count) == before
    end

    test "questions stay open", %{conn: conn} do
      conn = post(conn, "/questions", question_params())
      assert Phoenix.Controller.get_flash(conn, :info) == "Your question has been submitted."
    end
  end

  describe "when an admin closes questions in site settings" do
    setup do
      {:ok, _} = Registrations.SiteSettings.update(%Registrations.SiteSettings{}, %{questions_closed: true})
      :ok
    end

    test "the question form is hidden and submissions to it are refused", %{conn: conn} do
      refute html_response(get(conn, "/"), 200) =~ "question[question]"

      for path <- ["/questions", "/questions/"] do
        conn = post(build_conn(), path, question_params())
        assert redirected_to(conn) == "/"
        assert Phoenix.Controller.get_flash(conn, :error) == "Questions are closed."
      end
    end

    test "the waitlist form is hidden and submissions to it are refused", %{conn: conn} do
      refute html_response(get(conn, "/?placeholder=true"), 200) =~ "waitlist[email]"

      conn = post(build_conn(), "/waitlist", %{"waitlist" => %{"email" => "spam@example.com", "question" => "?"}})
      assert Phoenix.Controller.get_flash(conn, :error) == "Questions are closed."
    end

    test "registration stays open", %{conn: conn} do
      assert html_response(get(conn, "/registration/new"), 200) =~ "Register"
    end
  end

  describe "when an admin marks registration as late in site settings" do
    setup do
      {:ok, _} = Registrations.SiteSettings.update(%Registrations.SiteSettings{}, %{registration_late: true})
      :ok
    end

    test "the sign-up form warns but still creates the account", %{conn: conn} do
      assert html_response(get(conn, "/registration/new"), 200) =~
               "Registration is closed; however, you may continue and we will email you"

      before = Repo.aggregate(User, :count)

      post(build_conn(), "/registration", %{
        "user" => %{
          "email" => "late@example.com",
          "password" => "password1234",
          "password_confirmation" => "password1234"
        }
      })

      assert Repo.aggregate(User, :count) == before + 1
    end
  end

  test "with no site settings saved, the question form shows and accepts questions", %{conn: conn} do
    assert html_response(get(conn, "/"), 200) =~ "question[question]"

    conn = post(build_conn(), "/questions", question_params())
    assert Phoenix.Controller.get_flash(conn, :info) == "Your question has been submitted."
  end

  defp question_params do
    %{
      "question" => %{
        "name" => "Spammer",
        "email" => "spam@example.com",
        "subject" => "hi",
        "question" => "?"
      }
    }
  end

  test "the sign-up form renders normally when registration is open", %{conn: conn} do
    # No settings row means everything is open, so Pow serves the form.
    assert html_response(get(conn, "/registration/new"), 200) =~ "Register"
  end
end

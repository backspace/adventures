defmodule RegistrationsWeb.AuthorPoleControllerTest do
  use RegistrationsWeb.ConnCase
  use Registrations.SetAdventure, adventure: "landgrab"

  alias Registrations.Accounts
  alias Registrations.Landgrab
  alias Registrations.Landgrab.Attachment
  alias Registrations.Landgrab.Pole

  defp sign_in(conn, user), do: Pow.Plug.assign_current_user(conn, user, otp_app: :registrations)

  defp author do
    user = insert(:user, email: "author#{System.unique_integer([:positive])}@example.com")
    {:ok, _} = Accounts.assign_role(user.id, "author")
    user
  end

  defp jpeg_upload(filename \\ "pole.jpg") do
    {:ok, image} = Vix.Vips.Operation.black(400, 300)
    {:ok, bytes} = Vix.Vips.Image.write_to_buffer(image, ".jpg")
    path = Path.join(System.tmp_dir!(), "#{System.unique_integer([:positive])}-#{filename}")
    File.write!(path, bytes)
    %Plug.Upload{path: path, filename: filename, content_type: "image/jpeg"}
  end

  defp draft(creator, attrs \\ %{}) do
    {:ok, pole} =
      %{
        barcode: "POLE-#{System.unique_integer([:positive])}",
        latitude: 49.89,
        longitude: -97.13,
        creator_id: creator.id,
        status: "draft"
      }
      |> Map.merge(attrs)
      |> Landgrab.create_pole()

    pole
  end

  @pole_params %{
    "barcode" => "0123456789",
    "latitude" => "49.8951",
    "longitude" => "-97.1384",
    "accuracy_m" => "6.5",
    "label" => "Bus shelter",
    "accessibility_tags" => ["", "stairs"]
  }

  describe "access" do
    test "a visitor who isn't signed in is sent to log in and brought back", %{conn: conn} do
      conn = get(conn, "/author/poles/new")

      assert redirected_to(conn) == "/session/new?request_path=%2Fauthor%2Fpoles%2Fnew"
    end

    test "a signed-in user without the author role is told to ask an organiser", %{conn: conn} do
      user = insert(:user)

      body = conn |> sign_in(user) |> get("/author/poles") |> html_response(403)

      assert body =~ "Ask an organiser"
      assert body =~ user.email
    end

    test "a user without the author role can't create a pole", %{conn: conn} do
      conn |> sign_in(insert(:user)) |> post("/author/poles", %{"pole" => @pole_params})

      assert Repo.aggregate(Pole, :count) == 0
    end
  end

  describe "creating" do
    test "submits a draft pole with its location, tags and photo", %{conn: conn} do
      user = author()

      conn =
        conn
        |> sign_in(user)
        |> post("/author/poles", %{"pole" => Map.put(@pole_params, "photos", [jpeg_upload()])})

      assert redirected_to(conn) == "/author/poles"

      pole = Repo.get_by!(Pole, barcode: "0123456789")
      assert pole.status == :draft
      assert pole.creator_id == user.id
      assert pole.latitude == 49.8951
      assert pole.longitude == -97.1384
      assert pole.accuracy_m == 6.5
      assert pole.accessibility_tags == ["stairs"]
      assert pole.manual_offset_m == nil

      assert [attachment] = Repo.all(from(a in Attachment, where: a.pole_id == ^pole.id))
      assert attachment.creator_id == user.id
      assert attachment.content_type == "image/jpeg"
      assert is_binary(attachment.thumbnail_data)
    end

    test "without a location, re-renders the form and saves nothing", %{conn: conn} do
      params = Map.merge(@pole_params, %{"latitude" => "", "longitude" => "", "accuracy_m" => ""})

      body = conn |> sign_in(author()) |> post("/author/poles", %{"pole" => params}) |> html_response(200)

      assert body =~ "Get a location before submitting."
      assert body =~ ~s(value="0123456789")
      assert Repo.aggregate(Pole, :count) == 0
    end

    test "a barcode already on another pole is refused", %{conn: conn} do
      draft(insert(:user), %{barcode: "0123456789"})

      body = conn |> sign_in(author()) |> post("/author/poles", %{"pole" => @pole_params}) |> html_response(200)

      assert body =~ "Another pole already has this barcode."
      assert Repo.aggregate(Pole, :count) == 1
    end

    test "a file that isn't an image saves neither it nor the pole", %{conn: conn} do
      path = Path.join(System.tmp_dir!(), "notes-#{System.unique_integer([:positive])}.txt")
      File.write!(path, "not a photo")
      upload = %Plug.Upload{path: path, filename: "notes.txt", content_type: "text/plain"}

      body =
        conn
        |> sign_in(author())
        |> post("/author/poles", %{"pole" => Map.put(@pole_params, "photos", [upload])})
        |> html_response(200)

      assert body =~ "notes.txt isn’t an image"
      assert Repo.aggregate(Pole, :count) == 0
      assert Repo.aggregate(Attachment, :count) == 0
    end
  end

  describe "listing" do
    test "shows only the author's own poles, with edit links only on drafts", %{conn: conn} do
      user = author()
      mine = draft(user, %{label: "My draft"})
      reviewing = draft(user, %{label: "Under review", status: "in_review"})
      theirs = draft(author(), %{label: "Someone else's"})

      body = conn |> sign_in(user) |> get("/author/poles") |> html_response(200)

      assert body =~ "My draft"
      assert body =~ "Under review"
      refute body =~ "Someone else"
      assert body =~ "/author/poles/#{mine.id}/edit"
      refute body =~ "/author/poles/#{reviewing.id}/edit"
      refute body =~ theirs.id
    end
  end

  describe "editing" do
    test "updates the author's draft and adds a photo", %{conn: conn} do
      user = author()
      pole = draft(user, %{accessibility_tags: ["stairs"], label: "Old"})

      conn =
        conn
        |> sign_in(user)
        |> put("/author/poles/#{pole.id}", %{
          "pole" => %{
            "label" => "New",
            "latitude" => "49.9",
            "longitude" => "-97.2",
            "accessibility_tags" => [""],
            "photos" => [jpeg_upload()]
          }
        })

      assert redirected_to(conn) == "/author/poles"

      updated = Repo.get!(Pole, pole.id)
      assert updated.label == "New"
      assert updated.latitude == 49.9
      assert updated.accessibility_tags == []
      assert updated.status == :draft
      assert [_] = Landgrab.list_pole_attachment_ids(pole.id)
    end

    test "another author's draft is not found", %{conn: conn} do
      pole = draft(author(), %{label: "Theirs"})
      conn = sign_in(conn, author())

      assert conn |> get("/author/poles/#{pole.id}/edit") |> response(404)
      assert conn |> put("/author/poles/#{pole.id}", %{"pole" => %{"label" => "Mine now"}}) |> response(404)
      assert Repo.get!(Pole, pole.id).label == "Theirs"
    end

    test "the author's pole that is past draft can't be changed", %{conn: conn} do
      user = author()
      pole = draft(user, %{label: "Reviewing", status: "in_review"})

      conn = conn |> sign_in(user) |> put("/author/poles/#{pole.id}", %{"pole" => %{"label" => "Changed"}})

      assert redirected_to(conn) == "/author/poles"
      assert Phoenix.Controller.get_flash(conn, :error) == "Only drafts can be edited; this pole is in review."
      assert Repo.get!(Pole, pole.id).label == "Reviewing"
    end
  end

  describe "photos" do
    defp photo(pole, user) do
      %{path: path} = jpeg_upload()
      data = File.read!(path)

      {:ok, attachment} =
        Landgrab.create_attachment(%{
          pole_id: pole.id,
          data: data,
          content_type: "image/jpeg",
          byte_size: byte_size(data),
          creator_id: user.id
        })

      attachment
    end

    # The same action as the app's /landgrab/attachments/:id/thumb, so the
    # same rule: anyone signed in, no one signed out.
    test "serve the thumbnail to anyone signed in, as the app does", %{conn: conn} do
      user = author()
      attachment = user |> draft() |> photo(user)

      own = conn |> sign_in(user) |> get("/author/photos/#{attachment.id}")
      assert response(own, 200) == attachment.thumbnail_data
      assert get_resp_header(own, "content-type") == ["image/jpeg"]

      other = build_conn() |> sign_in(insert(:user)) |> get("/author/photos/#{attachment.id}")
      assert response(other, 200) == attachment.thumbnail_data

      signed_out = get(build_conn(), "/author/photos/#{attachment.id}")
      assert redirected_to(signed_out) =~ "/session/new"
    end

    test "the author removes a photo from their draft and keeps the others", %{conn: conn} do
      user = author()
      pole = draft(user)
      [removed, kept] = [photo(pole, user), photo(pole, user)]

      conn = conn |> sign_in(user) |> delete("/author/photos/#{removed.id}")

      assert redirected_to(conn) == "/author/poles/#{pole.id}/edit"
      assert Phoenix.Controller.get_flash(conn, :info) == "Photo removed."
      assert Landgrab.list_pole_attachment_ids(pole.id) == [kept.id]
    end

    test "another author's photo, and one on a pole past draft, stay", %{conn: conn} do
      owner = author()
      theirs = owner |> draft() |> photo(owner)
      assert conn |> sign_in(author()) |> delete("/author/photos/#{theirs.id}") |> response(404)

      reviewing = draft(owner, %{status: "in_review"})
      locked = photo(reviewing, owner)
      conn = build_conn() |> sign_in(owner) |> delete("/author/photos/#{locked.id}")
      assert redirected_to(conn) == "/author/poles"

      assert Repo.get(Attachment, theirs.id)
      assert Repo.get(Attachment, locked.id)
    end
  end
end

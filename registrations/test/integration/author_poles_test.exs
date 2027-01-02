defmodule Registrations.Integration.AuthorPoles do
  @moduledoc """
  Submitting a pole from the browser, as an author would from a phone. The
  location comes from the Geolocation API, so each test replaces
  `navigator.geolocation` with a stub before tapping the location button.
  """
  use RegistrationsWeb.FeatureCase
  use Registrations.SetAdventure, adventure: "landgrab"

  alias Registrations.Accounts
  alias Registrations.Landgrab.Pole
  alias Registrations.Pages.Login
  alias Registrations.Pages.Nav
  alias Wallaby.Query

  @location_status Query.css("[data-location-status]")

  setup %{session: session} do
    author = insert(:user, email: "author@example.com")
    {:ok, _} = Accounts.assign_role(author.id, "author")

    visit(session, "/")
    Login.login_as(session, "author@example.com", "Xenogenesis")
    Nav.assert_logged_in_as(session, "author@example.com")

    %{author: author}
  end

  defp stub_location(session, latitude, longitude, accuracy) do
    execute_script(session, """
    navigator.geolocation.getCurrentPosition = (success) =>
      success({coords: {latitude: #{latitude}, longitude: #{longitude}, accuracy: #{accuracy}}});
    """)
  end

  defp photo_path do
    {:ok, image} = Vix.Vips.Operation.black(400, 300)
    path = Path.join(System.tmp_dir!(), "author-pole-#{System.unique_integer([:positive])}.jpg")
    :ok = Vix.Vips.Image.write_to_file(image, path)
    path
  end

  test "an author submits a pole with their location and a photo, then edits it",
       %{session: session, author: author} do
    session
    |> click(Query.link("Your poles"))
    |> click(Query.link("Submit a pole"))
    |> fill_in(Query.text_field("Barcode"), with: "0123456789")

    stub_location(session, 49.8951, -97.1384, 7.6)

    session
    |> click(Query.button("Get my location"))
    |> assert_has(Query.css("[data-location-status]", text: "49.89510, -97.13840 · within 8 m"))
    |> assert_has(Query.button("Update location"))
    |> assert_has(Query.css("[data-pole-map] .leaflet-marker-icon"))
    |> assert_has(Query.css("[data-pole-map] .leaflet-control-attribution", text: "© CARTO"))
    |> attach_file(Query.file_field("Add photos"), path: photo_path())
    |> assert_has(Query.css("[data-photo-previews] img"))
    |> click(Query.button("Remove"))
    |> assert_has(Query.css("[data-photos-chosen]", text: "Photo removed."))
    |> refute_has(Query.css("[data-photo-previews] img"))
    |> attach_file(Query.file_field("Add photos"), path: photo_path())
    |> assert_has(Query.css("[data-photos-chosen]", text: "1 new photo, not saved yet."))
    |> fill_in(Query.text_field("Label"), with: "Bus shelter")
    |> click(Query.checkbox("Stairs"))
    |> click(Query.button("Submit pole"))

    Nav.assert_info_text(session, "Pole submitted.")
    assert_has(session, Query.css(".author-poles__item h3", text: "Bus shelter"))
    assert_has(session, Query.css("img.author-poles__thumb"))

    pole = Repo.get_by!(Pole, barcode: "0123456789")
    assert pole.creator_id == author.id
    assert {pole.latitude, pole.longitude, pole.accuracy_m} == {49.8951, -97.1384, 7.6}
    assert pole.accessibility_tags == ["stairs"]
    assert [_one_photo] = Registrations.Landgrab.list_pole_attachment_ids(pole.id)

    session
    |> click(Query.link("Edit Bus shelter"))
    |> assert_has(Query.css(".author-pole-photos img"))
    |> assert_has(Query.css("[data-pole-map] .leaflet-marker-icon"))
    |> fill_in(Query.text_field("Label"), with: "Shelter on Main")
    |> click(Query.button("Save pole"))

    Nav.assert_info_text(session, "Pole saved.")
    assert Repo.get!(Pole, pole.id).label == "Shelter on Main"

    session
    |> click(Query.link("Edit Shelter on Main"))
    |> accept_confirm(&click(&1, Query.button("Remove")))

    Nav.assert_info_text(session, "Photo removed.")
    refute_has(session, Query.css(".author-pole-photos img"))
    assert Registrations.Landgrab.list_pole_attachment_ids(pole.id) == []
  end

  test "submitting without a location asks for one and sends nothing", %{session: session} do
    session
    |> visit("/author/poles/new")
    |> fill_in(Query.text_field("Barcode"), with: "0123456789")
    |> click(Query.button("Submit pole"))
    |> assert_has(Query.css("[data-location-status].is-error", text: "Get a location before submitting."))

    assert Repo.aggregate(Pole, :count) == 0
  end

  # Chrome's fake camera plays a still of a Code 128 pole tag, so this runs
  # the real camera and decoder path.
  test "scanning a pole's barcode with the camera fills the barcode field",
       %{wallaby_metadata: metadata} do
    capabilities =
      update_in(Wallaby.Chrome.default_capabilities(), [:chromeOptions, :args], fn args ->
        args ++
          [
            "--use-fake-ui-for-media-stream",
            "--use-fake-device-for-media-stream",
            "--use-file-for-fake-video-capture=" <>
              Path.expand("../fixtures/pole-barcode-code128.mjpeg", __DIR__)
          ]
      end)

    {:ok, session} = Wallaby.start_session(metadata: metadata, capabilities: capabilities)
    on_exit(fn -> Wallaby.end_session(session) end)

    visit(session, "/")
    Login.login_as(session, "author@example.com", "Xenogenesis")
    Nav.assert_logged_in_as(session, "author@example.com")

    session
    |> visit("/author/poles/new")
    |> click(Query.button("Scan barcode"))
    |> assert_has(Query.css("[data-scan-status]", text: "Scanned 2202255."))
    |> assert_has(Query.button("Scan again"))

    assert has_value?(session, Query.text_field("Barcode"), "2202255")
  end

  test "a refused location permission says how to allow it", %{session: session} do
    visit(session, "/author/poles/new")

    execute_script(session, """
    navigator.geolocation.getCurrentPosition = (_success, failure) => failure({code: 1});
    """)

    session
    |> click(Query.button("Get my location"))
    |> assert_has(Query.css("[data-location-status]", text: "Location access is blocked."))

    assert text(session, @location_status) =~ "browser settings"
  end
end

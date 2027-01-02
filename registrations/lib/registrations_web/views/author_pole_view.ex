defmodule RegistrationsWeb.AuthorPoleView do
  use RegistrationsWeb, :view

  alias Registrations.Landgrab.AccessibilityTag

  # Authors read accessibility tags out of storyline, so these are the
  # app's author-facing labels (landgrab_app/lib/models/accessibility.dart),
  # not the in-storyline phrases participants see on /details.
  @tag_labels %{
    "stairs" => "Stairs",
    "strenuous" => "Physically strenuous",
    "steep" => "Steep incline",
    "heights" => "Heights",
    "uneven_surface" => "Uneven surface",
    "narrow_path" => "Narrow path",
    "dim_lighting" => "Dim lighting",
    "crouch_required" => "Crouch required",
    "reach_required" => "Reach required",
    "requires_hearing" => "Requires hearing",
    "requires_vision" => "Requires vision",
    "requires_nfc" => "Requires NFC"
  }

  def accessibility_tags, do: Enum.map(AccessibilityTag.all(), &{&1, Map.get(@tag_labels, &1, &1)})

  def status_label(:in_review), do: "in review"
  def status_label(status), do: to_string(status)

  def pole_title(%{label: label}) when is_binary(label) and label != "", do: label
  def pole_title(_pole), do: "Unlabelled pole"

  def location_text(latitude, longitude, accuracy_m) when is_number(latitude) and is_number(longitude) do
    coordinates = "#{format_coordinate(latitude)}, #{format_coordinate(longitude)}"

    if is_number(accuracy_m) do
      "#{coordinates} · within #{round(accuracy_m)} m"
    else
      coordinates
    end
  end

  def location_text(_latitude, _longitude, _accuracy_m), do: nil

  @doc """
  The app's basemap, CARTO Positron, as a Leaflet URL template. Without a
  key CARTO serves "API key required" placeholder tiles.
  """
  def map_tile_url do
    url = "https://{s}.basemaps.cartocdn.com/light_all/{z}/{x}/{y}{r}.png"

    case Application.get_env(:registrations, :carto_api_key) do
      key when is_binary(key) and key != "" -> url <> "?key=" <> URI.encode_www_form(key)
      _ -> url
    end
  end

  defp format_coordinate(value), do: :erlang.float_to_binary(value / 1, decimals: 5)

  @doc """
  The error for a field, as text, or nil. The form shows each one next to
  its field and links the field to it with `aria-describedby`.
  """
  def field_error(form, field) do
    case Keyword.get_values(form.errors, field) do
      [] -> nil
      [error | _] -> translate_error(error)
    end
  end

  @doc """
  The barcode's error, worded to say what to do about it.
  """
  def barcode_error(form) do
    case Keyword.get(form.errors, :barcode) do
      nil -> nil
      {_, [constraint: :unique, constraint_name: _]} -> "Another pole already has this barcode. Check the code you typed."
      {_, [validation: :required]} -> "Type the barcode from the pole."
      error -> "Barcode #{translate_error(error)}"
    end
  end
end

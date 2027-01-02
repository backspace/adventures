defmodule RegistrationsWeb.AuthorPoleController do
  @moduledoc """
  Pole authoring in a phone browser, for users with the `author` role. It is
  the browser-session counterpart of `Landgrab.DraftController`, which serves
  the app over the API token, and follows the same rules through the same
  context functions: an author submits poles as drafts and can edit only
  their own drafts.

  The location comes from the browser's Geolocation API (see
  `assets/js/landgrab/author-pole.js`) and arrives as plain form fields.
  Photos upload with the form and are stored like the app's attachments.
  """
  use RegistrationsWeb, :controller

  alias Registrations.Accounts
  alias Registrations.Landgrab
  alias Registrations.Landgrab.Pole
  alias RegistrationsWeb.AuthorPoleView

  plug :require_author

  @fields ~w(barcode label latitude longitude accuracy_m notes accessibility_tags accessibility_notes)

  def index(conn, _params) do
    %{poles: poles} = Landgrab.list_drafts_for_user(conn.assigns.current_user)
    photo_ids = Map.new(poles, &{&1.id, Landgrab.list_pole_attachment_ids(&1.id)})

    render(conn, "index.html", poles: poles, photo_ids: photo_ids)
  end

  def new(conn, _params) do
    render(conn, "new.html", changeset: Pole.changeset(%Pole{}, %{}))
  end

  def create(conn, %{"pole" => params}) do
    user = conn.assigns.current_user

    attrs =
      params
      |> pole_attrs()
      |> Map.merge(%{"creator_id" => user.id, "status" => "draft"})

    case save_with_photos(fn -> Landgrab.create_pole(attrs) end, params, user) do
      {:ok, _pole} ->
        conn
        |> put_flash(:info, "Pole submitted.")
        |> redirect(to: Routes.author_pole_path(conn, :index))

      {:error, {:photo, message}} ->
        changeset = %Pole{} |> Pole.changeset(attrs) |> photo_error(message, :insert)
        render(conn, "new.html", changeset: changeset)

      {:error, changeset} ->
        render(conn, "new.html", changeset: changeset)
    end
  end

  def edit(conn, %{"id" => id}) do
    with {:ok, pole} <- editable_pole(conn, id) do
      render(conn, "edit.html",
        pole: pole,
        changeset: Pole.changeset(pole, %{}),
        photo_ids: Landgrab.list_pole_attachment_ids(pole.id)
      )
    end
  end

  def update(conn, %{"id" => id, "pole" => params}) do
    with {:ok, pole} <- editable_pole(conn, id) do
      attrs = pole_attrs(params)

      case save_with_photos(fn -> Landgrab.update_pole(pole, attrs) end, params, conn.assigns.current_user) do
        {:ok, _pole} ->
          conn
          |> put_flash(:info, "Pole saved.")
          |> redirect(to: Routes.author_pole_path(conn, :index))

        {:error, {:photo, message}} ->
          render_edit_error(conn, pole, pole |> Pole.changeset(attrs) |> photo_error(message, :update))

        {:error, changeset} ->
          render_edit_error(conn, pole, changeset)
      end
    end
  end

  @doc """
  Serve a photo's thumbnail to the author of the pole it belongs to. The API
  route for attachments needs the app's token, so browser pages can't use it.
  """
  def photo(conn, %{"id" => id}) do
    user = conn.assigns.current_user

    with %{pole_id: pole_id} = attachment when is_binary(pole_id) <- Landgrab.get_attachment(id),
         %Pole{creator_id: creator_id} when creator_id == user.id <- Repo.get(Pole, pole_id) do
      {content_type, data} =
        case attachment do
          %{thumbnail_data: thumb} when is_binary(thumb) -> {"image/jpeg", thumb}
          _ -> {attachment.content_type, attachment.data}
        end

      conn
      |> put_resp_header("content-type", content_type)
      |> put_resp_header("cache-control", "private, max-age=31536000, immutable")
      |> send_resp(:ok, data)
    else
      _ -> send_resp(conn, :not_found, "Not found")
    end
  end

  @doc """
  Remove a photo from the author's own draft, by the same rules as editing
  it: another author's photo is a 404 and a pole past draft is read-only.
  """
  def delete_photo(conn, %{"id" => id}) do
    with %{pole_id: pole_id} = attachment when is_binary(pole_id) <- Landgrab.get_attachment(id),
         {:ok, pole} <- editable_pole(conn, pole_id) do
      {:ok, _} = Landgrab.delete_attachment(attachment)

      conn
      |> put_flash(:info, "Photo removed.")
      |> redirect(to: Routes.author_pole_path(conn, :edit, pole))
    else
      %Plug.Conn{} = conn -> conn
      _ -> send_resp(conn, :not_found, "Not found")
    end
  end

  defp render_edit_error(conn, pole, changeset) do
    render(conn, "edit.html",
      pole: pole,
      changeset: changeset,
      photo_ids: Landgrab.list_pole_attachment_ids(pole.id)
    )
  end

  # Another author's pole is a 404, as if it didn't exist; the author's own
  # pole past draft is read-only, so send them back to the list.
  defp editable_pole(conn, id) do
    user = conn.assigns.current_user

    case Repo.get(Pole, id) do
      %Pole{creator_id: creator_id, status: :draft} = pole when creator_id == user.id ->
        {:ok, pole}

      %Pole{creator_id: creator_id} = pole when creator_id == user.id ->
        conn
        |> put_flash(:error, "Only drafts can be edited; this pole is #{AuthorPoleView.status_label(pole.status)}.")
        |> redirect(to: Routes.author_pole_path(conn, :index))

      _ ->
        conn
        |> put_status(:not_found)
        |> put_view(RegistrationsWeb.ErrorView)
        |> render("404.html")
    end
  end

  # The tag checkboxes post an empty sentinel so that unchecking every box
  # still clears the tags.
  defp pole_attrs(params) do
    params
    |> Map.take(@fields)
    |> Map.update("accessibility_tags", [], &Enum.reject(&1, fn tag -> tag == "" end))
  end

  # The pole and its photos save together: a photo that can't be stored
  # rolls back the pole, so the author resubmits once rather than ending up
  # with a pole that silently lacks its photo.
  defp save_with_photos(save_pole, params, user) do
    uploads = params |> Map.get("photos", []) |> Enum.filter(&match?(%Plug.Upload{}, &1))

    Repo.transaction(fn ->
      with {:ok, pole} <- save_pole.(),
           :ok <- attach_photos(pole, uploads, user) do
        pole
      else
        {:error, reason} -> Repo.rollback(reason)
      end
    end)
  end

  defp attach_photos(pole, uploads, user) do
    Enum.reduce_while(uploads, :ok, fn upload, :ok ->
      case attach_photo(pole, upload, user) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp attach_photo(pole, %Plug.Upload{path: path, content_type: content_type, filename: filename}, user) do
    with true <- is_binary(content_type) and String.starts_with?(content_type, "image/"),
         {:ok, data} <- File.read(path),
         {:ok, _} <-
           Landgrab.create_attachment(%{
             pole_id: pole.id,
             data: data,
             content_type: content_type,
             byte_size: byte_size(data),
             creator_id: user.id
           }) do
      :ok
    else
      false -> {:error, {:photo, "#{filename} isn’t an image. Choose a photo instead."}}
      _ -> {:error, {:photo, "#{filename} couldn’t be saved. Choose it again and resubmit."}}
    end
  end

  defp photo_error(changeset, message, action) do
    changeset
    |> Ecto.Changeset.add_error(:photos, message)
    |> Map.put(:action, action)
  end

  defp require_author(conn, _opts) do
    case conn.assigns[:current_user] do
      nil ->
        conn
        |> put_flash(:info, "Log in to submit poles.")
        |> redirect(to: Routes.pow_session_path(conn, :new, request_path: current_path(conn)))
        |> halt()

      user ->
        if Accounts.has_role?(user, "author") do
          conn
        else
          conn
          |> put_status(:forbidden)
          |> render("not_author.html")
          |> halt()
        end
    end
  end
end

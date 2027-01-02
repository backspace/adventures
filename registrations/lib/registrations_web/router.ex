defmodule RegistrationsWeb.Router do
  use RegistrationsWeb, :router
  use Pow.Phoenix.Router
  use PowAssent.Phoenix.Router

  use Pow.Extension.Phoenix.Router,
    otp_app: :registrations,
    extensions: [PowResetPassword, PowInvitation, PowPersistentSession]

  alias Pow.Plug.RequireAuthenticated
  alias Pow.Plug.Session
  alias PowPersistentSession.Plug.Cookie
  alias RegistrationsWeb.Plugs.RegistrationClosed
  alias RegistrationsWeb.Plugs.ReloadUser
  alias RegistrationsWeb.Plugs.RequireRole
  alias RegistrationsWeb.Plugs.Settings

  pipeline :browser do
    plug(:accepts, ["html"])
    plug(:fetch_session)
    plug(:fetch_flash)
    plug(RegistrationClosed)
    plug(:protect_from_forgery)
    plug(:put_secure_browser_headers)

    plug(Settings)

    plug(Session, otp_app: :registrations)
    plug(Cookie)

    plug(PowAssent.Plug.Reauthorization,
      handler: RegistrationsWeb.PowAssent.ReauthorizationPlugHandler
    )
  end

  # Browser routes that need someone signed in, with no role required.
  pipeline :browser_signed_in do
    plug(RequireAuthenticated, error_handler: Pow.Phoenix.PlugErrorHandler)
  end

  pipeline :jsonapi do
    plug(JSONAPI.EnsureSpec)
    plug(JSONAPI.Deserializer)
    plug(JSONAPI.UnderscoreParameters)
  end

  pipeline :jsonapi_with_session do
    plug(:fetch_session)
    plug(:jsonapi)
  end

  pipeline :pow_api do
    plug(:accepts, ["json"])
    plug(RegistrationsWeb.PowAuthPlug, otp_app: :registrations)
    plug(RegistrationClosed)
  end

  pipeline :pow_api_protected do
    plug(RequireAuthenticated, error_handler: RegistrationsWeb.PowAuthErrorHandler)
    plug(ReloadUser)
  end

  pipeline :pow_json_api_protected do
    plug(JSONAPI.EnsureSpec)
    plug(JSONAPI.Deserializer)
    plug(JSONAPI.UnderscoreParameters)
    plug(RegistrationsWeb.PowAuthPlug, otp_app: :registrations)
    plug(RequireAuthenticated, error_handler: RegistrationsWeb.PowAuthErrorHandler)
  end

  pipeline :pow_json_api_protected_admin do
    plug(:pow_json_api_protected)
    plug(RegistrationsWeb.Plugs.AdminAPI)
  end

  pipeline :landgrab_author do
    plug(:accepts, ["json"])
    plug(RegistrationsWeb.PowAuthPlug, otp_app: :registrations)
    plug(Pow.Plug.RequireAuthenticated, error_handler: RegistrationsWeb.PowAuthErrorHandler)
    plug(ReloadUser)
    plug(RequireRole, role: "author")
  end

  pipeline :landgrab_validator do
    plug(:accepts, ["json"])
    plug(RegistrationsWeb.PowAuthPlug, otp_app: :registrations)
    plug(Pow.Plug.RequireAuthenticated, error_handler: RegistrationsWeb.PowAuthErrorHandler)
    plug(ReloadUser)
    plug(RequireRole, role: "validator")
  end

  pipeline :landgrab_supervisor do
    plug(:accepts, ["json"])
    plug(RegistrationsWeb.PowAuthPlug, otp_app: :registrations)
    plug(Pow.Plug.RequireAuthenticated, error_handler: RegistrationsWeb.PowAuthErrorHandler)
    plug(ReloadUser)
    plug(RequireRole, role: "validation_supervisor")
  end

  # Read access shared by authors and supervisors — the supervisor content
  # editor reuses the author's form, which needs to load and list regions.
  pipeline :landgrab_author_or_supervisor do
    plug(:accepts, ["json"])
    plug(RegistrationsWeb.PowAuthPlug, otp_app: :registrations)
    plug(Pow.Plug.RequireAuthenticated, error_handler: RegistrationsWeb.PowAuthErrorHandler)
    plug(ReloadUser)
    plug(RequireRole, any_of: ["author", "validation_supervisor"])
  end

  pipeline :skip_csrf_protection do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_flash
    plug :put_secure_browser_headers

    # Same Pow + PowAssent stack as `:browser`, minus `:protect_from_forgery`.
    # Apple's `response_mode: "form_post"` callback comes in as a
    # cross-origin POST from Apple's servers, so CSRF must be off, but
    # `Pow.Plug.Session` needs to run so the callback controller can
    # find its config in the conn (otherwise
    # `Pow.Phoenix.ViewHelpers.layout/1` raises `ConfigError`).
    plug Settings
    plug Session, otp_app: :registrations
    plug Cookie
  end

  scope "/" do
    pipe_through :skip_csrf_protection

    pow_assent_authorization_post_callback_routes()
  end

  scope "/" do
    pipe_through :browser

    pow_routes()
    pow_assent_routes()

    post("/invitations", RegistrationsWeb.InvitationController, :create)
    pow_extension_routes()
  end

  scope "/", RegistrationsWeb do
    # Use the default browser stack
    pipe_through(:browser)

    get("/install", InstallController, :index)

    post("/teams/build", TeamController, :build)
    get("/teams/cards", TeamController, :cards)
    post("/teams/:id/members", TeamController, :add_member, as: :team_member)
    delete("/teams/:id/members/:user_id", TeamController, :remove_member, as: :team_member)
    resources("/teams", TeamController)

    resources("/users", UserController, only: [:index])
    get("/details", UserController, :edit)
    put("/details", UserController, :update)

    resources("/messages", MessageController)
    post("/messages/send-backlog", MessageController, :deliver_backlog)
    post("/messages/:id/send", MessageController, :deliver)
    get("/messages/:id/preview", MessageController, :preview)

    resources "/settings", SettingsController

    get("/site-settings", SiteSettingsController, :edit, as: :site_settings)
    put("/site-settings", SiteSettingsController, :update, as: :site_settings)

    get("/landgrab-event", LandgrabEventController, :edit, as: :landgrab_event)
    put("/landgrab-event", LandgrabEventController, :update, as: :landgrab_event)

    get("/landgrab-answer-key", AnswerKeyController, :index, as: :landgrab_answer_key)

    # Pole authoring from a phone browser, for users with the `author` role:
    # the browser-session counterpart of /landgrab/drafts.
    resources("/author/poles", AuthorPoleController, only: [:index, :new, :create, :edit, :update])
    delete("/author/photos/:id", AuthorPoleController, :delete_photo, as: :author_photo)

    get("/user-roles", AdminUserRoleController, :index, as: :admin_user_role)
    post("/user-roles", AdminUserRoleController, :create, as: :admin_user_role)
    delete("/user-roles/:id", AdminUserRoleController, :delete, as: :admin_user_role)

    get("/delete", UserController, :delete_show)
    post("/delete", UserController, :delete)
    put("/delete", UserController, :delete)

    post("/questions", PageController, :questions)
    post("/waitlist", PageController, :waitlist)
    get("/_icon", PageController, :icon)
    # Consumes a signed one-shot URL minted by
    # `POST /powapi/session/exchange` — creates a Pow session cookie
    # for the user and redirects to /details so an in-app WebView can
    # render the site's account form.
    get("/session/exchange", SessionExchangeController, :redeem)
    get("/", PageController, :index)
  end

  # The app's photo thumbnails, for the pole authoring pages. The app reaches
  # the same action at /landgrab/attachments/:id/thumb with its token.
  scope "/author", RegistrationsWeb.Landgrab, as: :author do
    pipe_through([:browser, :browser_signed_in])

    get("/photos/:id", AttachmentController, :show_thumb, as: :photo)
  end

  scope "/api", RegistrationsWeb do
    pipe_through(:browser)

    get("/teams", TeamController, :index_json)
    patch("/users/voicepass", UserController, :voicepass)
  end

  scope "/powapi", RegistrationsWeb do
    pipe_through(:pow_api)

    resources("/registration", ApiRegistrationController, singleton: true, only: [:create])
    resources("/session", ApiSessionController, singleton: true, only: [:create, :delete])
    post("/session/renew", ApiSessionController, :renew)

    # Native "forgot password" — triggers the PowResetPassword email so the
    # app doesn't have to host the site's reset page (and its "Sign in with
    # Google" button, which Google blocks inside a WebView) in a WebView.
    post("/reset-password", ApiResetPasswordController, :create)

    get("/auth/:provider/new", ApiAuthorizationController, :new)
    post("/auth/:provider/callback", ApiAuthorizationController, :callback)

    # Mint a short-lived signed URL that a WebView can hit to
    # transition from API-token auth to a browser-cookie session on
    # the site (used by the app's "Manage details" button).
    post("/session/exchange", SessionExchangeController, :mint)
    get("/auth/:provider/mobile_bounce", ApiAuthorizationController, :mobile_bounce)
    # Apple uses OAuth `response_mode: "form_post"` (mandatory when
    # `email` or `name` scope is requested), so their callback arrives
    # as a POST. Same bounce action handles both — form-encoded body
    # params get merged into `conn.params` alongside query params.
    post("/auth/:provider/mobile_bounce", ApiAuthorizationController, :mobile_bounce)
    # Native Sign in with Apple on iOS — the client's already got a
    # verified identity token from Apple, so this skips the OAuth
    # code-exchange dance entirely.
    post("/auth/apple/native_callback", ApiAuthorizationController, :apple_native_callback)
  end

  scope "/waydowntown", RegistrationsWeb do
    pipe_through(:jsonapi)

    resources("/regions", RegionController, only: [:index])
    resources("/specifications", SpecificationController, only: [:index])
  end

  scope "/waydowntown", RegistrationsWeb do
    pipe_through([:pow_json_api_protected])

    resources("/regions", RegionController, only: [:create, :update])
  end

  scope "/waydowntown", RegistrationsWeb do
    pipe_through([:pow_json_api_protected_admin])

    resources("/regions", RegionController, only: [:delete])
    resources("/user-roles", UserRoleController, only: [:index, :create, :delete])
    get("/users", UserRoleController, :users)
  end

  scope "/waydowntown", RegistrationsWeb do
    pipe_through([:pow_json_api_protected])

    get("/team-negotiation", TeamNegotiationController, :show)

    resources "/participations", ParticipationController, only: [:create, :update]
    resources "/reveals", RevealController, only: [:create]

    resources("/runs", RunController, except: [:new, :edit, :delete, :update]) do
      post "/start", RunController, :start, as: :start
    end

    resources("/answers", AnswerController, only: [:create, :update, :delete])

    resources("/specifications", SpecificationController, only: [:create, :update])
    get("/specifications/mine", SpecificationController, :mine, as: :my_specifications)

    resources("/submissions", SubmissionController, only: [:create, :show])

    get("/specification-validations/mine", SpecificationValidationController, :mine, as: :my_validations)
    get("/specification-validations/supervise", SpecificationValidationController, :supervise, as: :supervise_validations)
    resources("/specification-validations", SpecificationValidationController, only: [:index, :show, :create, :update])

    resources("/validation-comments", ValidationCommentController, only: [:create, :update, :delete])

    get("/validators", UserRoleController, :validators)
  end

  scope "/powapi/telemetry", RegistrationsWeb.Api, as: :telemetry do
    pipe_through([:pow_api, :pow_api_protected])

    post("/app_opened", TelemetryController, :app_opened)
  end

  scope "/powapi", RegistrationsWeb.Api, as: :api do
    pipe_through([:pow_api, :pow_api_protected])

    post("/device-tokens", DeviceTokenController, :create)
  end

  scope "/landgrab", RegistrationsWeb.Landgrab, as: :landgrab do
    pipe_through([:pow_api, :pow_api_protected])

    get("/me", MeController, :show)
    post("/team/join", TeamController, :join)
    get("/event", EventController, :show)
    get("/poles", PoleController, :index)
    get("/poles/:barcode", PoleController, :show)
    post("/poles/:barcode/accommodation", PoleController, :accommodate)
    get("/attachments/:id", AttachmentController, :show)
    get("/attachments/:id/thumb", AttachmentController, :show_thumb)
    post("/puzzlets/:puzzlet_id/attempts", AttemptController, :create)
    get("/bathrooms", BathroomController, :index)
    get("/notifications", NotificationController, :index)
    post("/notifications/read", NotificationController, :mark_read)
    post("/notifications/:id/read", NotificationController, :set_read)
    post("/notifications/:id/unread", NotificationController, :set_unread)
    post("/notifications/:id/respond", NotificationController, :respond)
    get("/active-puzzlets", ActivePuzzletController, :index)
    post("/active-puzzlets", ActivePuzzletController, :create)
    delete("/active-puzzlets/:puzzlet_id", ActivePuzzletController, :delete)
  end

  scope "/landgrab/drafts", RegistrationsWeb.Landgrab, as: :landgrab_drafts do
    pipe_through([:landgrab_author])

    get("/mine", DraftController, :index)
    get("/nearby", DraftController, :nearby)
    post("/poles", DraftController, :create_pole)
    patch("/poles/:id", DraftController, :update_pole)
    delete("/poles/:id", DraftController, :delete_pole)
    post("/poles/:pole_id/attachments", AttachmentController, :create_for_pole)
    post("/puzzlets", DraftController, :create_puzzlet)
    patch("/puzzlets/:id", DraftController, :update_puzzlet)
    delete("/puzzlets/:id", DraftController, :delete_puzzlet)
    post("/puzzlets/:puzzlet_id/attachments", AttachmentController, :create_for_puzzlet)
    delete("/attachments/:id", AttachmentController, :delete)
  end

  scope "/landgrab/bathrooms", RegistrationsWeb.Landgrab, as: :landgrab_bathrooms_author do
    pipe_through([:landgrab_author])

    get("/mine", BathroomController, :mine)
    post("/", BathroomController, :create)
  end

  # PATCH/DELETE allow creator (typically an author) OR a supervisor
  # override. The controller's can_modify? does the actual gate; we just
  # need to be past auth here.
  scope "/landgrab/bathrooms", RegistrationsWeb.Landgrab, as: :landgrab_bathrooms do
    pipe_through([:pow_api, :pow_api_protected])

    patch("/:id", BathroomController, :update)
    delete("/:id", BathroomController, :delete)
  end

  # Region reads are open to authors and supervisors (the supervisor content
  # editor loads/lists regions); writes stay author-only.
  scope "/landgrab/regions", RegistrationsWeb.Landgrab, as: :landgrab_regions_read do
    pipe_through([:landgrab_author_or_supervisor])

    get("/", RegionController, :index)
    get("/:id", RegionController, :show)
  end

  scope "/landgrab/regions", RegistrationsWeb.Landgrab, as: :landgrab_regions do
    pipe_through([:landgrab_author])

    post("/", RegionController, :create)
    patch("/:id", RegionController, :update)
    delete("/:id", RegionController, :delete)
  end

  scope "/landgrab/validation", RegistrationsWeb.Landgrab, as: :landgrab_validation do
    pipe_through([:landgrab_validator])

    get("/mine", ValidationController, :mine)
    get("/validator-only-puzzlets", ValidationController, :list_validator_only_puzzlets)
    get("/scan", ValidationController, :resolve_scan)
    patch("/pole-validations/:id", ValidationController, :update_pole_validation)
    patch("/puzzlet-validations/:id", ValidationController, :update_puzzlet_validation)

    post("/pole-validations/:id/submit", ValidationController, :submit_pole_validation)
    post("/pole-validations/:id/unfindable", ValidationController, :mark_pole_unfindable)
    post("/puzzlet-validations/:id/submit", ValidationController, :submit_puzzlet_validation)

    post("/pole-validations/:validation_id/comments", ValidationController, :create_pole_comment)
    post("/puzzlet-validations/:validation_id/comments", ValidationController, :create_puzzlet_comment)

    patch("/pole-comments/:id", ValidationController, :update_pole_comment)
    patch("/puzzlet-comments/:id", ValidationController, :update_puzzlet_comment)
    delete("/pole-comments/:id", ValidationController, :delete_pole_comment)
    delete("/puzzlet-comments/:id", ValidationController, :delete_puzzlet_comment)
  end

  scope "/landgrab/supervision", RegistrationsWeb.Landgrab, as: :landgrab_supervision do
    pipe_through([:landgrab_supervisor])

    get("/dashboard", SupervisionController, :dashboard)
    get("/team_board", SupervisionController, :team_board)
    get("/wrong_answers", SupervisionController, :wrong_answers)
    get("/endgame", EndgameController, :show)
    put("/endgame", EndgameController, :update)
    put("/endgame/messages", EndgameController, :update_messages)
    post("/endgame/shift", EndgameController, :shift)
    get("/relief", ReliefController, :show)
    put("/relief", ReliefController, :update)
    get("/liberation", LiberationController, :show)
    put("/liberation", LiberationController, :update)
    post("/liberation/teams/:team_id/join", LiberationController, :join_team)
    get("/messages", OrganiserMessageController, :index)
    post("/messages", OrganiserMessageController, :create)
    post("/messages/:id/send", OrganiserMessageController, :send_message)
    get("/validators", SupervisionController, :list_validators)
    get("/poles", SupervisionController, :list_poles)
    get("/puzzlets", SupervisionController, :list_puzzlets)

    get("/poles/:id/validations", SupervisionController, :list_pole_validations)
    get("/puzzlets/:id/validations", SupervisionController, :list_puzzlet_validations)

    post("/assignments", SupervisionController, :bulk_assign)
    post("/reassignments", SupervisionController, :bulk_reassign)
    post("/acceptances", SupervisionController, :bulk_accept)
    post("/statuses", SupervisionController, :bulk_set_status)
    post("/poles/:id/validations", SupervisionController, :assign_pole)
    post("/puzzlets/:id/validations", SupervisionController, :assign_puzzlet)

    patch("/pole-validations/:id", SupervisionController, :update_pole_validation)
    patch("/puzzlet-validations/:id", SupervisionController, :update_puzzlet_validation)

    patch(
      "/pole-validations/:id/validator",
      SupervisionController,
      :reassign_pole_validation
    )

    patch(
      "/puzzlet-validations/:id/validator",
      SupervisionController,
      :reassign_puzzlet_validation
    )

    delete("/pole-validations/:id", SupervisionController, :unassign_pole_validation)
    delete("/puzzlet-validations/:id", SupervisionController, :unassign_puzzlet_validation)

    patch("/pole-comments/:id", SupervisionController, :update_pole_comment)
    patch("/puzzlet-comments/:id", SupervisionController, :update_puzzlet_comment)

    patch("/poles/:id", SupervisionController, :update_pole)
    patch("/puzzlets/:id", SupervisionController, :update_puzzlet)

    post("/puzzlets/:id/withdraw", SupervisionController, :withdraw_puzzlet)
  end

  scope "/fixme", RegistrationsWeb do
    pipe_through([:pow_json_api_protected])

    get("/session", SessionController, :show)
    post("/me", ApiUserController, :update)
  end

  if Mix.env() == :test do
    scope "/test", RegistrationsWeb do
      pipe_through(:pow_api)

      post("/reset", TestController, :reset)
    end
  end

  if Mix.env() == :dev do
    scope "/dev" do
      pipe_through [:browser]

      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end

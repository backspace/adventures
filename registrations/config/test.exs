import Config

config :logger, level: :warning

config :registrations, Registrations.Mailer, adapter: Swoosh.Adapters.Local

config :registrations, Registrations.Repo,
  adapter: Ecto.Adapters.Postgres,
  username: "postgres",
  password: "postgres",
  database: "registrations_test",
  hostname: "localhost",
  # Print only warnings and errors during test
  pool: Ecto.Adapters.SQL.Sandbox

config :registrations, RegistrationsWeb.Endpoint,
  http: [ip: {0, 0, 0, 0}, port: 4001],
  server: true,
  check_origin: false

config :registrations, start_endgame_announcer: false
config :registrations, start_liberation_announcer: false

config :wallaby,
  driver: Wallaby.Chrome,
  chrome: [headless: true],
  base_url: "http://localhost:4001",
  js_errors: false

# The polling announcers would fight the Ecto sandbox; the underlying
# maybe_announce_endgame/1 and maybe_invite_liberation_teams/1 are tested
# directly.

# Configure your database
# We don't run a server during test. If one is required,
# you can enable the server option below.

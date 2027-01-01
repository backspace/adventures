defmodule Registrations.Mixfile do
  use Mix.Project

  def project do
    [
      app: :registrations,
      version: "0.0.1",
      elixir: "~> 1.17",
      elixirc_paths: elixirc_paths(Mix.env()),
      compilers: [:phoenix] ++ Mix.compilers(),
      build_embedded: Mix.env() == :prod,
      start_permanent: Mix.env() == :prod,
      aliases: aliases(),
      deps: deps()
    ]
  end

  # Configuration for the OTP application.
  #
  # Type `mix help compile.app` for more information.
  def application do
    [mod: {Registrations.Application, []}, extra_applications: [:logger]]
  end

  # Specifies which paths to compile per environment.
  defp elixirc_paths(:test), do: ["lib", "test/support"]
  defp elixirc_paths(_), do: ["lib"]

  # Specifies your project dependencies.
  #
  # Type `mix help deps` for examples and options.
  defp deps do
    [
      {:phoenix, "~> 1.6.0"},
      {:phoenix_pubsub, "~> 2.0"},
      {:phoenix_ecto, "~> 4.0"},
      {:ecto_sql, "~> 3.0"},
      {:postgrex, ">= 0.12.2"},
      {:phoenix_html, "~> 3.0"},
      {:phoenix_live_view, "~> 0.17.11"},
      {:gettext, "~> 0.9"},
      {:eqrcode, "~> 0.1.10"},
      {:phoenix_live_reload, "~> 1.0", only: :dev},
      {:plug_cowboy, "~> 2.1"},
      {:plug, "~> 1.7"},
      {:barlix, "~> 0.6.4"},
      {:pigeon, "~> 2.0"},
      {:goth, "~> 1.4"},
      {:pow, "~> 1.0.28"},
      {:pow_assent, "~> 0.4.15"},
      {:redix, "~> 1.5.1"},
      {:mix_test_watch, "~> 1.0", only: [:dev, :test], runtime: false},
      {:wallaby, "~> 0.30.0", only: :test},
      {:ex_machina, "~> 2.7.0", only: :test},
      {:bcrypt_elixir, "~> 3.0"},
      {:swoosh, "~> 1.9"},
      {:telemetry_metrics, "~> 0.6"},
      {:telemetry_poller, "~> 1.0"},
      {:premailex, "~> 0.3.19"},
      {:jason, "~> 1.0"},
      {:ex_cldr, "~> 2.33"},
      {:ex_cldr_numbers, "~> 2.28"},
      {:ex_cldr_lists, "~> 2.10"},
      {:floki, "~> 0.34"},
      {:tzdata, "~> 1.1"},
      {:junit_formatter, "~> 3.3", only: [:test]},
      {:wait_for_it, "~> 1.3", only: [:test]},
      {:sentry, "~> 10.0"},
      {:hackney, "~> 1.19"},
      {:assertions, "0.19.0", only: :test},
      {:jsonapi, "~> 1.8"},
      {:styler, "~> 1.0.0"},
      {:yaml_elixir, "~> 2.11"},
      {:email_checker, "~> 0.2"},
      {:geo, "~> 3.6"},
      {:geo_postgis, "~> 3.7"},
      {:con_cache, "~> 1.0"},
      {:esbuild, "~> 0.8", runtime: Mix.env() == :dev},
      {:dart_sass, "~> 0.7", runtime: Mix.env() == :dev},
      {:vix, "~> 0.31"}
    ]
  end

  # Aliases are shortcut or tasks specific to the current project.
  # For example, to create, migrate and run the seeds file at once:
  #
  #     $ mix ecto.setup
  #
  # See the documentation for `Mix` for more info on aliases.
  defp aliases do
    [
      "ecto.setup": ["ecto.create", "ecto.migrate", "run priv/repo/seeds.exs"],
      "ecto.reset": ["ecto.drop", "ecto.setup"],
      "db.migrate": [
        "ecto.migrate",
        "ecto.dump -d ../unmnemonic_devices_vrs/tests/fixtures/schema.sql"
      ],
      "db.rollback": [
        "ecto.rollback",
        "ecto.dump -d ../unmnemonic_devices_vrs/tests/fixtures/schema.sql"
      ],
      test: ["ecto.create --quiet", "ecto.migrate", "test"],
      "assets.setup": ["esbuild.install --if-missing", &install_sass/1],
      "assets.build": ["esbuild registrations", "sass registrations"],
      "assets.deploy": [
        "esbuild registrations --minify",
        "sass registrations --no-source-map --style=compressed"
      ]
    ]
  end

  # Replaces `mix sass.install --if-missing`. dart_sass (through 0.8.0) only
  # accepts certificate chains with two intermediates, but GitHub's release
  # downloads now send three (Let's Encrypt YE2, Root YE, ISRG Root X2), so its
  # installer fails with {:bad_cert, :max_path_length_reached}. This downloads
  # the same archive with a depth of 3 and puts it where dart_sass expects it.
  defp install_sass(_args) do
    Mix.Task.run("loadpaths")
    version = DartSass.configured_version()

    unless DartSass.bin_version() == {:ok, version} do
      {:ok, _} = Application.ensure_all_started(:inets)
      {:ok, _} = Application.ensure_all_started(:ssl)

      [dart, snapshot] = DartSass.bin_paths()
      target = dart |> Path.basename() |> String.replace_prefix("dart-", "")
      url = ~c"https://github.com/sass/dart-sass/releases/download/#{version}/dart-sass-#{version}-#{target}.tar.gz"

      ssl = [
        verify: :verify_peer,
        cacerts: :public_key.cacerts_get(),
        depth: 3,
        customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
      ]

      {:ok, {{_, 200, _}, _, archive}} =
        :httpc.request(:get, {url, []}, [ssl: ssl], body_format: :binary)

      {:ok, files} = :erl_tar.extract({:binary, archive}, [:compressed, :memory])
      files = Map.new(files)

      File.mkdir_p!(Path.dirname(dart))
      File.write!(dart, files[~c"dart-sass/src/dart"])
      File.chmod!(dart, 0o755)
      File.write!(snapshot, files[~c"dart-sass/src/sass.snapshot"])
    end
  end
end

# Registrations

This site is to advertise and collect registrations for adventures.

To start your Phoenix app:

  1. Install dependencies with `mix deps.get`
  2. Create and migrate your database with `mix ecto.create && mix ecto.migrate`
  3. Start Phoenix endpoint with `mix phoenix.server`

Now you can visit [`localhost:4000`](http://localhost:4000) from your browser.

## Running several worktrees at once

From `registrations/` in any extra worktree, run

    ADVENTURE=landgrab LOCAL_HOSTNAME=<host>.<tailnet>.ts.net bin/dev-instance

The first run claims a free slot N for the worktree, clones
`registrations_dev` into `registrations_dev_<worktree directory>`, installs
what the worktree is missing, migrates, and starts the server on HTTPS port
4443+N and HTTP port 4100+N. Later runs reuse the slot and the database.
Slots are shared by every checkout on the machine, in
`~/.local/state/registrations-dev-instances/`. A worktree without
`config/dev.secret.exs` gets a link to the shared
`~/.config/adventures/dev.secret.exs`.
`bin/dev-instance info` shows the URL, and `bin/dev-instance drop` deletes
the database and frees the slot. Plain `mix phx.server` still uses 4000, 4443
and `registrations_dev`.

Ready to run in production? Please [check our deployment guides](http://www.phoenixframework.org/docs/deployment).

## Learn more

  * Official website: http://www.phoenixframework.org/
  * Guides: http://phoenixframework.org/docs/overview
  * Docs: http://hexdocs.pm/phoenix
  * Mailing list: http://groups.google.com/group/phoenix-talk
  * Source: https://github.com/phoenixframework/phoenix

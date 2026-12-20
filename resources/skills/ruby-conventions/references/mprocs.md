# mprocs

[mprocs](https://github.com/pvolok/mprocs) reads `mprocs.yaml` at the repository root and gives each process its own scrollable pane, so a backend stack trace stays readable while a frontend build prints. It owns starting and stopping, so Ctrl-C does not leave a server holding its port; do not hand-roll process-group signalling in a task runner.

## The common form: one command string per process

```yaml
procs:
  puma: bundle exec puma -C config/puma.rb
  sidekiq: bundle exec sidekiq -C config/sidekiq.yml
  css: bun run watch:css
  js: bun run build:js:schema-viewer && sleep 10000000
  browser: sleep 3 && open http://localhost:3000 && sleep 10000000
  logs: tail -f log/development.log
```

- A one-shot command ends in `&& sleep 10000000`, so its pane and output stay after it succeeds.
- A `browser` process sleeps briefly, then opens the app.

## The object form

Use it when a bare string cannot express the process:

```yaml
procs:
  api:
    shell: bundle exec hanami server
    cwd: hanami
  frontend:
    shell: pnpm run dev
    cwd: frontend
    stop: SIGTERM
```

- `shell` (a string) or `cmd` (an array), exactly one.
- `cwd` sets the working directory, for a monorepo with several deployable trees. A leading `<CONFIG_DIR>` expands to the directory holding the config, so paths do not depend on where mprocs started.
- `env`, `add_path`, `autostart` (default true), `autorestart` (default false).
- `stop` is how `x` and quitting stop the process: `SIGINT`, `SIGTERM`, `SIGKILL`, `hard-kill`, `{send-keys: [...]}` or `{cmd: "docker compose down"}`.

## Keys

`q` quits and soft-kills everything, `Q` force-quits, `C-a` moves focus between the process list and the output, `j`/`k` or the arrows select a process, `x` stops it and `s` starts it again.

## Scaffolded Procfiles

Rails and Hanami generate `Procfile.dev` and a `bin/dev` that runs Foreman. Hanami's `bin/dev` installs Foreman into the global gem set when it is missing, so the command behaves differently on each machine. Replace both with `mprocs.yaml` and a `just dev` recipe that runs `mprocs`.

When a deployment target requires `Procfile.dev` and it is the single source of truth, run it directly with `mprocs --procfile Procfile.dev`.

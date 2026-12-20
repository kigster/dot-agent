# Decisions on the project-justfile skill

A bundled skill that gives every repository a justfile with the same standard recipes, creating the file or merging into the one it has.

## Location

- The skill ships with the gem at `resources/skills/project-justfile/`.
- Its evals live in `evals/` beside it and stay in the repository: the gemspec leaves `resources/skills/*/evals/` out of the gem, and `package_spec` checks that.

## The standard recipes

- Every justfile carries `setup`, `test`, `lint`, `ci`, `install`, `dev`, `info` and `homebrew`, each acting on the whole repository.
- `ci` depends on `lint`, then `test`.
- `setup` runs `brew bundle --no-upgrade`, then each ecosystem's dependency install (`bundle install`, `npm ci` or its package manager's equivalent, `cargo fetch`, `uv sync`, `go mod download`). A repository without a `Brewfile` gets a minimal one listing the tools the recipes call.
- `install` installs the checkout on this machine: `rake install` for a gem, a global install of the packed tarball for an npm package, `cargo install` into `~/.cargo/bin` for a Rust crate, `uv tool install` for a Python CLI, `go install` for Go.
- `dev` starts a web app's dev server (`bin/dev`, `npm run dev`). For a CLI it runs the checkout's own executable with the arguments passed through (`bundle exec exe/<cli>`, `cargo run --`, `node <bin>`, `uv run <cli>`, `go run ./cmd/<cli>`), never a globally installed copy. For a library it opens a console (`bin/console`, `irb -Ilib`, `node`, `uv run python`); Rust runs `bacon` and Go serves `go doc -http`, since neither has a console.
- `info` prints the one-line summary in ANSI bold (plain under `NO_COLOR` or when piped), a blank line, then the longer description. Both come from the manifest (gemspec, `package.json`, `Cargo.toml`, `pyproject.toml`), with the README's first paragraph as the fallback for the longer one.
- `homebrew` prints on STDOUT the formula stanza for the GitHub tarball of tag `v<version>`: `url`, `version`, `sha256`, `license`, the dependencies and a `def install ... end` method for the ecosystem. The version comes from the manifest and the repository from `git remote get-url origin`. When the repository has no `origin`, `origin` is not on GitHub, `git ls-remote` fails, or the tag is not pushed, it prints why on STDERR and exits non-zero. Casks are not supported.
- A recipe that cannot apply to the project (`install` for an unpublished web app) still exists, and prints why on STDERR and exits 1.

## Ecosystems

- Ruby (`Gemfile`, `*.gemspec`), Node and TypeScript (`package.json`, with npm, pnpm, Yarn or Bun picked from the lockfile), Rust (`Cargo.toml`), Python with uv (`pyproject.toml`) and Go (`go.mod`), detected from their manifests.
- A polyglot repository combines them: `setup`, `lint` and `test` run every ecosystem's commands. `install`, `dev`, `info` and `homebrew` follow the primary ecosystem; the agent asks when two manifests both describe something shippable.

## Merging into an existing justfile

- Existing recipes, settings, variables, aliases, imports and comments stay byte for byte. Nothing is renamed or rewritten.
- A standard name already used for the standard job is kept as it is. When it falls short of the standard (a kept `test` that takes no `*args`), the report says so and the recipe stays unchanged.
- A standard name used for something else is left alone, and the standard recipe is added under a suffix naming the ecosystem (`install-gem`, `install-npm`, `install-cargo`). The agent reports every clash.
- A merged file gains no new settings. A new file starts with `set shell := ["bash", "-euo", "pipefail", "-c"]`.

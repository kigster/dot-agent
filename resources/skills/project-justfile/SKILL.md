---
name: project-justfile
description: "Create a repository's justfile, or merge into the one it has, so it carries eight standard recipes: setup, test, lint, ci, install, dev, info and homebrew, for Ruby, Node or TypeScript, Rust, Python (uv) and Go projects. Use when asked to add a justfile, set up just, add make-style targets or project setup tasks, standardize a project's commands, or print a Homebrew formula snippet for a release."
---

# Project justfile

Every repository gets one justfile at its root holding the eight **standard recipes** below, each acting on the whole repository. An existing justfile is **merged into**: everything already in it stays byte for byte, and the standard recipes are added around it.

| Recipe     | Does                                                                                                                         |
| ---------- | ---------------------------------------------------------------------------------------------------------------------------- |
| `setup`    | `brew bundle --no-upgrade` from the `Brewfile`, then every ecosystem's dependency install                                    |
| `lint`     | every ecosystem's linters                                                                                                    |
| `test`     | every ecosystem's tests, passing `*args` through                                                                             |
| `ci`       | `ci: lint test`, an empty body: lint, then test                                                                              |
| `install`  | installs this checkout on this machine: `rake install`, a global npm install, `cargo install` into `~/.cargo/bin`, and so on |
| `dev`      | starts the project locally: a web app's dev server, the checkout's own CLI with `*args`, or a library's console              |
| `info`     | the one-line summary in bold, a blank line, then the longer description                                                      |
| `homebrew` | prints the formula stanza (`url`, `version`, `sha256`, `license`, the install method) for tag `v<version>`; no casks         |

## 1. Detect the ecosystems

Each manifest at the root names an ecosystem. Read the reference for every one you find before writing anything:

| Manifest               | Ecosystem         | Reference                                    |
| ---------------------- | ----------------- | -------------------------------------------- |
| `*.gemspec`, `Gemfile` | Ruby              | [references/ruby.md](references/ruby.md)     |
| `package.json`         | Node, TypeScript  | [references/node.md](references/node.md)     |
| `Cargo.toml`           | Rust              | [references/rust.md](references/rust.md)     |
| `pyproject.toml`       | Python, with `uv` | [references/python.md](references/python.md) |
| `go.mod`               | Go                | [references/go.md](references/go.md)         |

For each ecosystem, also settle its **kind**, which decides `dev` and `install`: a **web app**, a **CLI** (it ships an executable), or a **library**. The reference says how to tell.

A **polyglot** repository (a Rails app with a `package.json`, a gem with a Rust extension) combines them: `setup`, `lint` and `test` run every ecosystem's commands in turn. `install`, `dev`, `info` and `homebrew` follow the **primary** ecosystem, the one whose manifest carries the project's name and version. When two manifests both describe something shippable, ask the user which is primary.

## 2. Read the existing justfile

Look for `justfile`, `Justfile` or `.justfile` at the root. If one exists, edit that file and read it whole. Then list what is already taken, imports included:

```bash
just --dump --dump-format json | jq '{recipes: (.recipes | keys), aliases: (.aliases | keys), settings, assignments: (.assignments | keys)}'
just --show <recipe>     # one recipe's body, for each standard name that is taken
```

A recipe, an alias and an imported recipe all occupy a name: just refuses to parse two of them with the same name, and under `set allow-duplicate-recipes` the later one silently wins. Treat any of them as taken.

## 3. Plan each recipe

Sort each of the eight standard recipes into one **verdict**:

- **added**: nothing uses the name. Add the standard recipe.
- **kept**: the name is taken and already does the standard job, in whatever words (`test: bundle exec rspec`, `ci: lint test-coverage`, `alias test := spec`). Leave it as it is.
- **suffixed**: the name is taken for something else (`install` deploys to a staging box). Leave it as it is, add the standard recipe as `<name>-<tool>`, where `<tool>` names the primary ecosystem: `gem`, `npm` (or `pnpm`, `yarn`, `bun`), `cargo`, `uv`, `go`. So `install-gem`, `install-npm`, `install-cargo`, `dev-npm`, `info-cargo`. Tell the user about every clash. If the suffixed name is taken too, ask.

Never rename, rewrite, reorder or delete an existing recipe, alias, variable, setting, import or comment.

`ci` depends on the standard recipes by the names they ended up with: `ci: lint test-cargo` when `test` was suffixed.

## 4. Write

**A new justfile** starts with these settings, then the recipes in the order of the table at the top:

```just
set shell := ["bash", "-euo", "pipefail", "-c"]

[private]
default:
    @just --list
```

The private `default` makes a bare `just` list the recipes instead of running the first one.

**A merged justfile** gains recipes appended after its last one, and no new settings: a `set shell` or `set positional-arguments` added now would change how the existing recipes run. Write the new recipes so they work under the file's shell (`sh` when it sets none): keep bashisms inside shebang recipes.

For every recipe:

- Take its body from the ecosystem's reference. Fill each `<placeholder>` with the real value read from the repository: the executable's name, the gem's require path.

- Doc comment, per the `justfile-style` convention: a one-line recipe's comment is the command itself (`# cargo test "$@"`). Multi-line and shebang recipes get a short descriptive comment.

- `test`, `lint` and `dev` take `*args`, carry the `[positional-arguments]` attribute and pass `"$@"`, so `just test spec/foo_spec.rb:12` works and `just dev "Harbour Station"` reaches the program as one argument. `{{ args }}` would split it at the space. The attribute is per recipe, so it changes nothing else in a merged file:

  ```just
  # bundle exec exe/ledgerline "$@"
  [positional-arguments]
  dev *args:
      bundle exec exe/ledgerline "$@"
  ```

- Keep recipes short. Logic past a few lines goes in a shebang recipe (`#!/usr/bin/env bash` then `set -euo pipefail`). Reach for a script under `bin/` only when a recipe outgrows twenty lines.

- A recipe that cannot apply (`install` in a web app that ships no package, `homebrew` for a library) still exists: it prints why on STDERR and exits 1.

### setup and the Brewfile

```just
# Install the Brewfile's tools, then the project's dependencies
setup:
    if command -v brew >/dev/null; then brew bundle --no-upgrade; fi
    <each ecosystem's install command, one per line>
```

When the repository has no `Brewfile`, create a minimal one listing only what the recipes call: `brew "just"`, the runtime manager or toolchain, and the linters and helpers the ecosystem references name (`jq`, `golangci-lint`). An existing `Brewfile` is merged like the justfile: add missing lines, change none.

### info

One shebang recipe for every ecosystem; the reference supplies the two commands:

```just
# Print the one-line summary in bold, a blank line, then the longer description
info:
    #!/usr/bin/env bash
    set -euo pipefail
    summary=$(<summary command>)
    description=$(<description command>)
    bold=$'\e[1m' reset=$'\e[0m'
    if [[ -n "${NO_COLOR:-}" || ! -t 1 ]]; then bold='' reset=''; fi
    printf '%s%s%s\n\n%s\n' "$bold" "$summary" "$reset" "$description"
```

The summary comes from the manifest's short field. The description comes from its long field when that differs from the summary. A manifest with only a one-line description (`Cargo.toml`, `package.json`) leaves the longer text to the README, and so does `go.mod`, which has none. The README's text is its first paragraph that is not a heading, badge, HTML or code, and not the summary itself:

````bash
awk -v skip="$summary" '
  /^```/ { fence = !fence; next }
  fence { next }
  /^(#|\[!\[|!\[|<)/ || /^[[:space:]]*$/ {
    if (text != "" && text != skip) { print text; found = 1; exit }
    text = ""; next
  }
  { text = (text == "" ? $0 : text " " $0) }
  END { if (!found && text != "" && text != skip) print text }
' README.md
````

### homebrew

Read [references/homebrew.md](references/homebrew.md) for the recipe and each ecosystem's install method.

## 5. Verify

Done when every line below holds:

- `just --list` parses the file and shows each standard recipe under its final name, next to every recipe the file had before.
- `just --dry-run <recipe>` prints the expected commands for each standard recipe, and `just --dry-run ci` shows lint, then test.
- `just info` prints the summary, a blank line and the description, and `NO_COLOR=1 just info` prints no escape codes.
- `just homebrew` prints the stanza, or, when the tag is not pushed, the STDERR message and a non-zero exit.
- In a merged file, `git diff` shows only added lines.
- `just lint` and `just test` pass when the dependencies are already installed and the suites are quick. A failure that comes from the project's code, not from the recipe, goes in the report.

`setup`, `install` and `dev` change the machine or start a long-running process: dry-run them, and run them only when the user asks.

## 6. Report

A table of the eight standard recipes with each one's verdict and command, then every clash, then any file created besides the justfile. When a kept recipe falls short of the standard without clashing (a kept `test`, `lint` or `dev` that takes no `*args`), leave it as it is and say what it lacks in the report:

| Recipe    | Verdict                   | Runs                                 |
| --------- | ------------------------- | ------------------------------------ |
| `test`    | kept                      | `node --test test/`                  |
| `install` | suffixed as `install-npm` | `npm install --global <tarball>`     |
| `setup`   | added                     | `brew bundle --no-upgrade`, `npm ci` |

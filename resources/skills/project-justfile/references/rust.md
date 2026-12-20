# Rust recipes

Detected by `Cargo.toml`. In a workspace, the primary crate is the root `[package]`; a virtual workspace with no root package means asking the user which member ships.

## Kind

- **Web app**: depends on a server framework (`axum`, `actix-web`, `rocket`) and has a binary.
- **CLI**: a `[[bin]]` table or `src/main.rs`.
- **Library**: `src/lib.rs` only.

## Manifest fields

`cargo metadata` resolves workspace inheritance (`version.workspace = true`) that a `sed` over `Cargo.toml` would miss:

```bash
field() {
  cargo metadata --no-deps --format-version 1 \
    | jq -r --arg manifest "$(pwd -P)/Cargo.toml" --arg field "$1" '.packages[] | select(.manifest_path == $manifest) | .[$field]'
}
summary=$(field description)   # also: field version, field license
```

`pwd -P`, not `$PWD`: cargo reports the resolved path, so under a symlinked directory (`/tmp` on macOS) `$PWD` matches nothing and every field comes back empty. `description` in `Cargo.toml` is one line and there is no longer field, so `info` prints it as the summary and takes the longer description from the README named by `readme` (the `awk` in SKILL.md). A license expression such as `MIT OR Apache-2.0` becomes `license any_of: ["MIT", "Apache-2.0"]` in the formula.

## Recipes

```just
# Install the Brewfile's tools, then the project's dependencies
setup:
    if command -v brew >/dev/null; then brew bundle --no-upgrade; fi
    cargo fetch

# Check formatting, then run clippy with warnings as errors
[positional-arguments]
lint *args:
    cargo fmt --check
    cargo clippy --all-targets "$@" -- -D warnings

# cargo test "$@"
[positional-arguments]
test *args:
    cargo test "$@"

# cargo install --path . --locked
install:
    cargo install --path . --locked
```

- `install`: puts the binaries in `~/.cargo/bin` (or `$CARGO_HOME/bin`). In a workspace: `--path <member dir>`. `--locked` needs a committed `Cargo.lock`; drop it when the crate has none. A library has nothing to install: print that on STDERR and exit 1.

## dev

| Kind    | Recipe body                                                                 |
| ------- | --------------------------------------------------------------------------- |
| Web app | `cargo run`                                                                 |
| CLI     | `[positional-arguments]` and `dev *args:`, then `cargo run --quiet -- "$@"` |
| Library | `bacon`                                                                     |

With several binaries, name one: `cargo run --quiet --bin <cli> -- "$@"`. Rust has no console, so a library's `dev` is [bacon](https://dystroy.org/bacon/), which re-checks and re-tests on every save.

## Brewfile

`brew "just"`, `brew "rustup"`, `brew "jq"` (for `info` and `homebrew`), and `brew "bacon"` for a library.

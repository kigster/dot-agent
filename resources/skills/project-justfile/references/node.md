# Node and TypeScript recipes

Detected by `package.json`. The lockfile names the package manager, written `<pm>` below:

| Lockfile                | `<pm>` | Install command                                                                 |
| ----------------------- | ------ | ------------------------------------------------------------------------------- |
| `pnpm-lock.yaml`        | `pnpm` | `pnpm install --frozen-lockfile`                                                |
| `yarn.lock`             | `yarn` | `yarn install --immutable` (Yarn 2+), `yarn install --frozen-lockfile` (Yarn 1) |
| `bun.lock`, `bun.lockb` | `bun`  | `bun install --frozen-lockfile`                                                 |
| `package-lock.json`     | `npm`  | `npm ci`                                                                        |
| none                    | `npm`  | `npm install`                                                                   |

## Kind

- **Web app**: a `dev` script in `package.json`, or a framework config (`next.config.*`, `vite.config.*`, `astro.config.*`, `nuxt.config.*`).
- **CLI**: a `bin` field.
- **Library**: neither.

## Manifest fields

```bash
node -p 'require("./package.json").description'   # summary
node -p 'require("./package.json").version'       # version
node -p 'require("./package.json").license'       # license
```

`description` in `package.json` is one line and there is no longer field, so `info` prints it as the summary and takes the longer description from the README (the `awk` in SKILL.md).

## Recipes

```just
# Install the Brewfile's tools, then the project's dependencies
setup:
    if command -v brew >/dev/null; then brew bundle --no-upgrade; fi
    npm ci

# npm test -- "$@"
[positional-arguments]
test *args:
    npm test -- "$@"

# Pack this checkout and install the tarball globally
install:
    #!/usr/bin/env bash
    set -euo pipefail
    tarball=$(npm pack --silent | tail -1)
    trap 'rm -f "$tarball"' EXIT
    npm install --global "./$tarball"
```

- `setup`: the install command from the table above.
- `test`: `npm test -- "$@"`; `pnpm test "$@"`, `yarn test "$@"`, `bun run test "$@"`. Plain `bun test` runs Bun's own runner, not the `test` script.
- `lint`: the `lint` script when there is one (`<pm> run lint "$@"`). Otherwise the configured tool: `npx eslint . "$@"` with an `eslint.config.*`, `npx biome check . "$@"` with a `biome.json`. Add `npx tsc --noEmit` on its own line when there is a `tsconfig.json` and the lint script does not type-check already. Nothing configured: check syntax with `for f in <bin and lib files>; do node --check "$f"; done`, say so in the report, and propose a linter.
- `install`: `npm pack` builds what a registry install would get (it runs `prepare` and `prepack`), so the global copy does not depend on the checkout. Use `npm` whatever `<pm>` is: it ships with Node and needs no global-bin setup. An application that is not published (`"private": true`) has nothing to install: print that on STDERR and exit 1.

## dev

| Kind    | Recipe body                                                                                           |
| ------- | ----------------------------------------------------------------------------------------------------- |
| Web app | `<pm> run dev`                                                                                        |
| CLI     | `[positional-arguments]` and `dev *args:`, then `node <bin path> "$@"`, the path from the `bin` field |
| Library | `node --interactive --eval "globalThis.pkg = require('.')"`                                           |

When `bin` points at build output (`dist/cli.js`) that a `build` script produces, build first: `<pm> run build && node dist/cli.js "$@"`. When the CLI is TypeScript run straight from source, `npx tsx src/cli.ts "$@"`. Never call the bare command name: that finds the globally installed copy.

## Brewfile

`brew "just"`, `brew "node"` (or `brew "volta"` when `package.json` has a `volta` key), and `brew "pnpm"` for pnpm, `tap "oven-sh/bun"` with `brew "oven-sh/bun/bun"` for Bun. Yarn comes from `corepack enable`.

# Go recipes

Detected by `go.mod`.

## Kind

- **Web app**: a `main` package that starts an HTTP server (`http.ListenAndServe`, or a framework such as `gin`, `echo`, `chi`).
- **CLI**: a `main` package at the root or under `cmd/<cli>/`.
- **Library**: no `main` package.

## Manifest fields

`go.mod` names the module and nothing else:

- **Summary**: the first sentence of the README's first paragraph. **Description**: that whole paragraph, through the `awk` in SKILL.md.
- **Version**: the latest tag, since Go versions modules by tag: `git describe --tags --abbrev=0 | sed 's/^v//'`.
- **License**: read `LICENSE` now and write its SPDX identifier into the recipe as a literal (`license="MIT"`). It changes too rarely to parse on every run.

## Recipes

```just
# Install the Brewfile's tools, then the project's dependencies
setup:
    if command -v brew >/dev/null; then brew bundle --no-upgrade; fi
    go mod download

# Vet, then fail on any file gofmt would change
[positional-arguments]
lint *args:
    go vet "$@" ./...
    test -z "$(gofmt -l .)"

# go test "$@" ./...
[positional-arguments]
test *args:
    go test "$@" ./...

# go install ./...
install:
    go install ./...
```

- `lint`: `golangci-lint run "$@"` instead when the repository has a `.golangci.yml`.
- `test`: flags go before the package pattern, hence `"$@" ./...`.
- `install`: puts the binaries in `$(go env GOBIN)`, or `$(go env GOPATH)/bin` when that is empty. A single CLI under `cmd/`: `go install ./cmd/<cli>`. A library has nothing to install: print that on STDERR and exit 1.

## dev

| Kind    | Recipe body                                                                                    |
| ------- | ---------------------------------------------------------------------------------------------- |
| Web app | `go run .`, or `go run ./cmd/<server>`                                                         |
| CLI     | `[positional-arguments]` and `dev *args:`, then `go run ./cmd/<cli> "$@"` (or `go run . "$@"`) |
| Library | `go doc -http`                                                                                 |

Go has no console, so a library's `dev` serves its documentation locally (`go doc -http`, Go 1.25 and newer).

## Brewfile

`brew "just"`, `brew "go"`, and `brew "golangci-lint"` when the repository configures it.

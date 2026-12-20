# Python recipes

Detected by `pyproject.toml`. Every command goes through [uv](https://docs.astral.sh/uv/), so nothing depends on which Python is first on `PATH`.

## Kind

- **Web app**: `manage.py` (Django), or a dependency on `fastapi` or `flask` with an app module.
- **CLI**: a `[project.scripts]` table.
- **Library**: neither.

## Manifest fields

`tomllib` needs Python 3.11 or newer, which `uv run --no-project` finds or installs; macOS's own `python3` is older:

```bash
uv run --no-project python -c 'import tomllib; print(tomllib.load(open("pyproject.toml", "rb"))["project"]["description"])'
uv version --short                                                  # version, dynamic versions included
uv run --no-project python -c 'import tomllib; print(tomllib.load(open("pyproject.toml", "rb"))["project"]["license"])'
```

`license` may be a string (`"MIT"`) or a table (`{text = "MIT"}`); read whichever the file has. `pyproject.toml` has no long description field: `info` takes it from the `readme` file it names, or `README.md`.

## Recipes

```just
# Install the Brewfile's tools, then the project's dependencies
setup:
    if command -v brew >/dev/null; then brew bundle --no-upgrade; fi
    uv sync

# Lint and check formatting with ruff
[positional-arguments]
lint *args:
    uv run ruff check . "$@"
    uv run ruff format --check .

# uv run pytest "$@"
[positional-arguments]
test *args:
    uv run pytest "$@"

# uv tool install --reinstall .
install:
    uv tool install --reinstall .
```

- `lint`: add `uv run mypy .` or `uv run pyright` on its own line when the project configures one. No linter configured: say so in the report and propose ruff.
- `install`: puts the `[project.scripts]` executables in `~/.local/bin`. A library or web app has nothing to install: print that on STDERR and exit 1.

## dev

| Kind    | Recipe body                                                         |
| ------- | ------------------------------------------------------------------- |
| Django  | `uv run python manage.py runserver`                                 |
| FastAPI | `uv run fastapi dev <module path>`                                  |
| Flask   | `uv run flask --app <module> run --debug`                           |
| CLI     | `[positional-arguments]` and `dev *args:`, then `uv run <cli> "$@"` |
| Library | `uv run python`                                                     |

`uv run <cli>` runs the script from the project's environment, which `uv sync` built from this checkout.

## Brewfile

`brew "just"` and `brew "uv"`. Linters come from the project's dev dependencies, not from Homebrew.

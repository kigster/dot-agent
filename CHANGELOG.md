## [Unreleased]

## [1.0.1] - 2026-12-20

- Split the `ruby-cli-tools` skill: `SKILL.md` keeps the generator steps, rules R1 to R11 and the Launcher; command design rules move to `references/cli-design.md`, and project files and layout to `references/project-layout.md`, so an agent loads only the branch it is on.
- `ruby-conventions` now names `ui.multi_spinner` (dry-cli-ui) for concurrent progress in a `ruby-cli-tools` CLI and `TTY::Spinner::Multi` elsewhere, matching `ruby-cli-tools` rule R8.

## [1.0.0] - 2026-12-20

First functional release. `dot-agent` builds a machine's coding-agent environment (agents, executables, skills, plugins and instructions) from one personal profile, a private git repository holding a single YAML configuration. Requires Ruby 4.0 or newer.

- Add the `dota` executable and its commands: `generate`, `install`, `refresh`, `list`, `agents`, `executables`, `config validate`, `examples`, `version`, `completion`, `checkout` and `configure`. Every command that writes takes `-n` / `--dry-run`.
- Add `dota generate [NAME [REMOTE]]`: create a personal profile (`curated`, `custom` or `minimal`), and with NAME commit it and publish it as a private GitHub repository through `gh` (or push to REMOTE), after a YES/NO question that `-y` skips and `-n` previews. dota never handles a token; a failure after the commit keeps the profile and prints the command to retry.
- Add `dota configure [--with EDITOR]`: open the profile's configuration in vscode, cursor, vim, emacs, a JetBrains IDE, or `$VISUAL` / `$EDITOR`, then validate it. It is the one way to edit the configuration.
- Add `dota checkout REPO`: clone the private profile repository into the profile directory on a new machine, into a directory private to you (mode 0700). A URL with credentials in it is refused; a signal stops git and removes the scratch directory.
- Add `dota install` and `dota refresh`: assemble the skills and plugins the configuration selects, copy them into `~/.agents` as real files with a record of where each came from, and link every agent's instructions file to one `~/.agents/AGENTS.md`. A source removed from the configuration, or a skill a filter no longer selects, leaves `~/.agents` on the next run.
- Add sources of five kinds: the skills this gem ships (`bundled: true`), a directory in the profile (`local:`), a git repository (`repo:`) holding skills or plugins, a `command` that writes skills or plugins, and a `framework` that installs files on its own. Repository and bundled sources take `include_skills` and `exclude_skills` filters, and any source can be scoped to some coding agents with `agents:` and `exclude_agents:`.
- Ship fourteen skills (conventions for Ruby, Python and Markdown, PostgreSQL schema and class-specific skills, `pr-review-cycle`, `multi-agent-work`, `project-justfile` and more) and four helper scripts: `pr-review-labels` (also an executable on your `PATH`), `setup-worktree`, `create-branch-name` and `create-worktree`.
- Never write over a file or directory dot-agent did not copy, or one edited since: conflicts are reported and skipped, and `--overwrite` saves the old copy under `~/.agents/.backups` first. dot-agent never asks for, reads or stores a credential. The specs run git and the CLI in isolation from the developer's own configuration and home directory.
- Port the foundation: the `Dot::Agent` namespace, the error hierarchy and exit codes, `Paths`, `SafePath`, `Reporter`, `Selection`, `Launcher`, the configuration schema and its documentation.

## [0.0.1] - 2026-12-20

- Reserve the gem name on RubyGems; no functionality yet.

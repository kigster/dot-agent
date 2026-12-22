## [Unreleased]

- Add `dota local`, which holds everything about your private profile: `generate` (`g`), `commit` (`c`), `push` (`p`), `pull` and `clone` (`l`). **Breaking:** `dota generate` is now `dota local generate` and `dota checkout` is now `dota local clone`; the old names are gone.
- `dota local generate` without REPO creates the private GitHub repository `dot-agent-$USER`.
- Add `dota local commit` (runs the `config validate` checks first), `dota local push` and `dota local pull` (fast-forward only).
- No git that `dota` starts follows `GIT_DIR` or the other variables that tie git to one repository, so a run from a git hook or alias works on the profile and its sources only.
- `dota configure` first asks which configuration to start from: Ruby, Python, JS/TS, Claude Code, Codex, Gemini Neon, Minimal, Complete, or Select manually. `--flow` takes the same choice without a terminal. **Breaking:** `--flow custom` is now `--flow manual`, and `dota configure` no longer starts with the questions about each block.
- `dota configure` then opens your context files (`context/*.md`) one by one in your editor and commits the ones you write in, and nothing else. `--no-context` skips this; without a terminal it is skipped.
- `dota configure` makes the usual desktop editors wait (`EDITOR=code` runs `code --wait`), and says what to do when an editor returns at once anyway.
- `dota configure` keeps the coding agents chosen last time when nobody is asked.
- `dota configure` can install Google's Antigravity CLI (`agy`).
- `dota install` and `dota refresh` no longer pull the repository around a source checkout whose `.git` is damaged, such as a home directory kept in git; `dota install --refetch` clones the source again.
- A `dota local generate` that fails, or is stopped by a signal, also removes the parent directories it created and restores the mode of an empty directory it was given. A full disk or a missing permission is reported as itself, no longer as a missing git.
- Only Enter or y accepts the commit and push that `dota install` offers. Ctrl-D, Ctrl-Z, a closed terminal and keys pressed before the question was shown no longer do, and a closed terminal no longer hangs `dota configure`.
- `dota local push`, and the push `dota install` offers, name the address the profile goes to.
- `dota --help` groups the commands under headings.
- Add an integration test (`just integration`, and a CI job on Linux and macOS): it takes the built gem through a user's whole life with `dota` in throwaway homes.
- Add `dota hooks [AGENT...]` and the `hooks:` section of the configuration: declare hooks once, in the format Claude Code and Codex share, and merge them into each agent's own settings, with a backup and a record of what was added. `--typescript` generates plugins that run them in Amp, opencode 2 and Pi. Hook scripts live in the profile's `src/hooks/`.
- Add `dota concept`, the first command in the help. `dota concept explain` prints what dota is for as coloured text, or opens it in `less` (`--less`), as Markdown (`--markdown`) or as a PDF (`--pdf`); `-o FILE` saves it instead, and `-o -` writes it to STDOUT. `dota concept show` draws how the commands fit together as boxes and arrows, coloured by what each box is, under yellow headings on a dark band, and `dota concept mermaid` opens the same flowcharts in your browser, drawn by Mermaid.
- Add `dota local remove` (`r`): remove the files and links `dota` installed on this machine, then the local profile. It lists them and asks first (`-y` skips the question, `-n` only lists), keeps every file you edited or added, and refuses while the profile holds anything its remote does not.
- Record every file `dota` installs, with its SHA-256, and every link, with its target, in `~/.agents/.dot-agent-installed.csv`. It replaces `~/.agents/.dot-agent-copies.json`, which can be deleted. Nothing is migrated: the next `dota install` records every copy that still matches its source, and reports any other as a conflict.
- A run killed while it replaces or removes a skill leaves no half skill behind that the next run would take for an edited one.
- New runtime dependency: `csv`, a bundled gem since Ruby 3.4.
- New runtime dependencies: `asciidoctor-pdf`, `asciidown` and `tty-markdown`, loaded only by `dota concept explain`. The gem also carries a copy of [merbmaid](https://github.com/peterc/merbmaid), which draws the diagrams.
- Fix a password or token reaching the screen when a repository URL was mistyped (`https:/TOKEN@host/x`, a space or a `/` in the password, no scheme): `dota local clone` and `dota local generate` refuse such an address without printing it, and refuse whitespace in anything but a path. Everything dota prints masks passwords in URLs: the error that quotes a wrong command line, `dota list`, and a source's `repo:` or `install:` included.
- Refuse a URL, or an address with a password, given as `--profile` or as the DIRECTORY of `dota local generate`, without printing it; it was turned into a path and shown with its password.
- `dota config validate` names a number JSON has no form for (`.inf`, `.nan`) and exits 78.
- `dota local clone` refuses a repository whose `config` folder is a symbolic link.
- `DOT_AGENT_ROOT`, `AGENTS_DIR`, `CLAUDE_DIR` and `DOT_AGENT_RESOURCES`: an empty value counts as unset, and a relative one is refused with exit status 64.
- `dota agents` and `dota executables` print their list on STDOUT, like `dota list`. They refuse `--reinstall` outside `install` and `-n` with `list` (exit 64), and suggest `dota agents install NAME` when NAME was typed in place of a verb. Naming an entry that has no `installer:` or `update:` line to run exits 78 instead of 0.
- Fix a second `dota install` that removed every skill and plugin when the home or work directory is reached through a symlink. A run no longer removes anything the configuration still asks for, whatever it takes it for, and machines the bug has already hit get their skills back.
- Fix every install after a `kill -9` refusing with "already there and dota has no record of making it": each checkout is recorded before it is moved into place, and each source as soon as it is placed.
- Fix Ctrl-Z suspending `dota`, and Ctrl-\\ killing it, when pressed while a question was being drawn. Ctrl-Z now ends the question, and Ctrl-\\ does nothing. Keys pasted behind an answer no longer answer the yes-or-no question after it.
- Fix `create-worktree` and `setup-worktree` ending with status 141 and no message, on a busy machine or with a long list of worktrees. A worktree could be left without its `.env` and keys.
- `dota install` and `dota refresh` exit 1 when an installer or a source failed, after installing everything else, and name what failed. They used to exit 0. Every `✗` line fails the run, with `-n` too.
- Fix source fetching: a command source does not run when `git init` fails, a missing git fails each source instead of the whole run, a filter that takes over a second fails its source instead of hanging, and a plugin's symlinks are installed as the files they lead to. `.git` is no longer copied into `plugins/`.
- A run killed at any step of placing a source leaves the old plugin or the new one, whole, and the next run finishes the work. That holds for `~/.agents` too.
- What is in the work directory and comes from no source is named on every run, and a plugin that dota cannot replace no longer keeps its skills away.
- Fix every agent and executable with `exists: command -v NAME` reading as missing on Linux, so each `dota install` ran its installer again: `exists:`, `installer:` and `update:` now always run through `/bin/sh`.
- **Breaking:** `dota install` and every other command now refuse whatever `dota config validate` refuses, with exit code 78 and before anything is changed. Newly refused by them: a block, `installer:`, `adopt:` or `agents:` with nothing after it, an empty file, a tool name with white space or `/`, `adopt:` as a string, an empty filter, a `repo:` that is not text, and a name used twice in `agents:` or `executables:`. [README.md](README.md#latest-release-backwards-compatibility) says what to write instead. A number under `agents:` no longer ends in a Ruby error. `dota config validate` also refuses blank command lines and filters that are not regular expressions.

## [1.0.1] - 2026-12-20

- Split the `ruby-cli-tools` skill: `SKILL.md` keeps the generator steps, rules R1 to R11 and the Launcher; command design rules move to `references/cli-design.md`, and project files and layout to `references/project-layout.md`, so an agent loads only the branch it is on.
- `ruby-conventions` now names `ui.multi_spinner` (dry-cli-ui) for concurrent progress in a `ruby-cli-tools` CLI and `TTY::Spinner::Multi` elsewhere, matching `ruby-cli-tools` rule R8.

## [1.0.0] - 2026-12-20

First functional release. `dot-agent` builds a machine's coding-agent environment (agents, executables, skills, plugins and instructions) from one personal profile, a private git repository holding a single YAML configuration. Requires Ruby 4.0 or newer.

- Add the `dota` executable and its commands: `generate`, `install`, `refresh`, `list`, `agents`, `executables`, `config validate`, `examples`, `version`, `completion`, `checkout` and `configure`. Every command that writes takes `-n` / `--dry-run`.
- Set a machine up in four steps: `dota generate REPO` → `dota configure` → `dota install` → `dota refresh`.
- Add `dota generate REPO [DIRECTORY]`: create the profile repository and publish it, asking nothing. A REPO of `NAME` or `OWNER/NAME` becomes a private GitHub repository through `gh`; an address (a colon, or a path starting with `/`, `./`, `../` or `~`) is an existing empty repository to push to. It writes no configuration, and `-n` previews. dota never handles a token; a failure after the commit keeps the profile and prints the command to retry.
- Add `dota configure`: write the profile's configuration from the shipped one, block by block (each source, each bundled skill, each executable: keep, remove its filters, or drop it), then ask which coding agents you use and fill in each one's vendor installer. `--flow curated|custom|minimal`, `--answers FILE` and `-y` run it without questions; the answers are saved as the next run's defaults, and a changed configuration is backed up first. `--edit` opens the configuration in vscode, cursor, vim, emacs, a JetBrains IDE, or `$VISUAL` / `$EDITOR`, then validates it.
- Add `dota checkout REPO`: clone the private profile repository into the profile directory on a new machine, into a directory private to you (mode 0700). A URL with credentials in it is refused; a signal stops git and removes the scratch directory.
- Add `dota install` and `dota refresh`: assemble the skills and plugins the configuration selects, copy them into `~/.agents` as real files with a record of where each came from, and link every agent's instructions file to one `~/.agents/AGENTS.md`. A source removed from the configuration, or a skill a filter no longer selects, leaves `~/.agents` on the next run. After a successful install, `install` lists the profile's changes and offers to commit and push them (`-y` accepts).
- Add sources of five kinds: the skills this gem ships (`bundled: true`), a directory in the profile (`local:`), a git repository (`repo:`) holding skills or plugins, a `command` that writes skills or plugins, and a `framework` that installs files on its own. Repository and bundled sources take `include_skills` and `exclude_skills` filters, and any source can be scoped to some coding agents with `agents:` and `exclude_agents:`.
- Ship fourteen skills (conventions for Ruby, Python and Markdown, PostgreSQL schema and class-specific skills, `pr-review-cycle`, `multi-agent-work`, `project-justfile` and more) and four helper scripts: `pr-review-labels` (also an executable on your `PATH`), `setup-worktree`, `create-branch-name` and `create-worktree`.
- Never write over a file or directory dot-agent did not copy, or one edited since: conflicts are reported and skipped, and `--overwrite` saves the old copy under `~/.agents/.backups` first. dot-agent never asks for, reads or stores a credential. The specs run git and the CLI in isolation from the developer's own configuration and home directory.
- Port the foundation: the `Dot::Agent` namespace, the error hierarchy and exit codes, `Paths`, `SafePath`, `Reporter`, `Selection`, `Launcher`, the configuration schema and its documentation.

## [0.0.1] - 2026-12-20

- Reserve the gem name on RubyGems; no functionality yet.

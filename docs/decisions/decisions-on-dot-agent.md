# Decisions on dot-agent

## Packaging

- The repository is the Ruby gem `dot-agent`, module `Dot::Agent`, files under `lib/dot/agent/`.
- One executable, `dota`. The program name in help and usage text is `dota`.
- The gem's floor is Ruby 4.0, which dry-cli-help and dry-cli-ui need. Its runtime dependencies are ordinary gemspec dependencies.
- Everything the gem installs lives under `resources/` and ships inside the gem: `skills/`, `config/AGENTS.md` (the generic half of `~/.agents/AGENTS.md`), `bin/` (the helper scripts), `hooks/` (the TypeScript of the generated plugins), `profile/` (the template `generate` copies), and the configuration template and schema.
- The working tree (`.sources/`, `skills/`, `plugins/`) is built under `~/.local/share/dot-agent`, then copied into `~/.agents`.
- `DOT_AGENT_ROOT`, `AGENTS_DIR`, `CLAUDE_DIR` and `DOT_AGENT_RESOURCES` move each directory, for development and for specs; `CODEX_HOME`, `XDG_CONFIG_HOME`, `GROK_HOME` and `PI_CODING_AGENT_DIR` move the agents' own directories.
- An empty value of any of these variables counts as unset. A relative value of one of dota's own four is a usage error (64) that names the variable, since the directory would move with the working directory. A relative value of an agent's own variable, or of `XDG_CONFIG_HOME`, counts as unset, as the XDG specification says.
- The version is a literal in `lib/dot/agent/version.rb`.
- `dot-agent` replaces `agent-sync` and keeps no backwards compatibility with it: the owner is the only user moving over. No code detects an `agent-sync` installation. Moving over is `gem uninstall agent-sync --all --executables`, then `dota install --overwrite`, which saves each replaced item under `~/.agents/.backups`.

## Command line

- Built per the `ruby-cli-tools` skill: dry-cli, dry-cli-help, dry-cli-autocomplete, dry-cli-ui, Zeitwerk, a `Launcher`, and an in-process Aruba suite. Specs run commands through the Launcher rather than spawning processes, so the suite stays fast.
- A human runs these commands to create and manage the local agentic environment. Coding agents run it only when that person asks, through the slash commands it installs.
- Every command that sets up the agentic environment is a subcommand of `dota`:
  - `concept explain`: print what dota is for, in words, from one AsciiDoc document; `--less`, `--markdown` and `--pdf` show it in a pager or another application. `-o FILE` writes the text, Markdown or PDF to FILE and opens nothing; it replaces a file only with `--overwrite`, and `-` is STDOUT, where a PDF is refused on a terminal.
  - `concept show`: draw how the commands fit together, as boxes and arrows in the terminal. All boxes are equally wide. The background says what a box is: a dota command, one that runs git, a destructive one (white on red), a note or a repository. It looks as the page of `concept mermaid` does in the dark, whatever the colours of the terminal: a band with the title and the legend, then each diagram on a panel under a yellow heading, with lavender arrows. It takes the nearest of the 256 colours when `COLORTERM` does not promise true colour. The colours differ in lightness or in blue, for people who see red and green alike. Without colour there is no legend, only capitals and blank lines around the headings.
  - `concept mermaid`: open the flowcharts of `concept show` in the browser. The page is a template in the gem; only the charts are inserted at run time. It needs the internet: it loads one exact version of Mermaid 13 from a CDN, because the script is megabytes. It takes the classic single-file build, which loads nothing later, so one hash covers all of it; the ES module build fetches files no hash covers. Without it the page shows each chart's source. The page is light or dark as the browser prefers, until the reader picks one with its button; paper gets the light one. The boxes have the same colours in both. All boxes have the same small corner radius, except labels, which are pills with a soft shadow, as on GitHub. Boxes have the kinds and colours of `concept show`, and chart headings are yellow in the dark. The word dota is mustard yellow in the dark and green in the light. On a phone the branches of a chart stack and nothing scrolls sideways.
  - `concept sdlc`: open the review cycle on the same page, with every label in its colour on GitHub. A box at the top says how to call `/github-complete`, a note says what the cycle is, and the two verdicts that allow a merge are explained.
  - `local generate [REPO] [DIRECTORY]`: create the personal profile, the private git repository every other command reads, and publish it to REPO. [decisions-on-profile-setup.md](decisions-on-profile-setup.md) holds the order of the four setup commands.
  - `local commit`, `local push`, `local pull`: keep the profile in step with `origin`. [decisions-on-profile-setup.md](decisions-on-profile-setup.md) has the rules.
  - `local clone REPO`: clone the private profile repository into the profile directory.
  - `local gather`: copy the skills and plugins somebody had before `dota` into the profile. [decisions-on-existing-skills.md](decisions-on-existing-skills.md) has the rules.
  - `local purge`: remove the skills and plugins `dota` did not install, agent by agent. The same file has the rules.
  - `local remove`: take what `dota` installed off this machine, the local profile last. [decisions-on-install-record.md](decisions-on-install-record.md) has the rules.
  - `install`: assemble skills and plugins from the profile's configuration (`Sources`), copy them into `~/.agents` with every link resolved (`Copier`), then link `~/.agents` into `~/.claude` and every agent's instructions file to `~/.agents/AGENTS.md` (`Linker`). [decisions-on-file-manifest.md](decisions-on-file-manifest.md) says which installed skills it updates.
  - `refresh`: move every repository to its newest commit and record it ([decisions-on-recorded-commits.md](decisions-on-recorded-commits.md)), copy the changed skills and plugins over the ones in `~/.agents`, and relink. Runs no agent, executable or command installers.
  - `list`: every configured source, its commit, how it is narrowed, and what it installed, with `dota`'s own skills as an owner of their own. A profile without a configuration has no sources, which is an answer and not an error. Reads only.
  - `agents [list|install|update] [NAME...]` and `executables ...`: report the entries of that block (the default), install what is missing (`--reinstall` reruns an installer for one already here), or run each `update:` line. The report is a deliverable, on STDOUT. A flag the verb does not take is a usage error (64). An entry asked for by name with no `installer:` or `update:` to run is refused (78) before any other entry's line runs.
  - `hooks [AGENT...]`: put the hooks of the configuration into each agent. [decisions-on-hooks.md](decisions-on-hooks.md) holds the rules.
  - `examples`: print `configuration.example.yml`.
  - `configure`: write the profile's `config/configuration.yml` from one or more that the gem ships; `--edit` opens it in an editor and validates it.
  - `config validate [FILE]`: check that file (default: the profile's) against `configuration.schema.json` and the installer's own checks.
- Flags name their action: `--overwrite` replaces what is in `~/.agents` and repoints links aimed elsewhere; `--refetch` fetches every source again, atomically. There is no `--force`. `-n` / `--dry-run` works on every command that changes the profile, the configuration or what is installed; `concept` commands, which write one file at most, have no such flag.
- `install` installs no executable on its own: `openlanes` and `agent-lock` are ordinary `executables:` entries in the profile.
- `install --[no-]skills`, `--[no-]plugins` and `--[no-]agents-md` are three-state, through one `Selection`:
  - none installs everything;
  - `--x` (combinable) installs only those parts and only the steps they need;
  - `--no-x` installs everything except x;
  - `--x` with `--no-y` is a usage error, exit 2.
- The three options have no default, so absent differs from `--no-x`. Everything no selector names (context, bin, the source fetch, executables) is the core, in every run but a `--x` one. `--agents-md` alone fetches no source and installs nothing else.
- Nothing in `lib/` calls `exit`. Errors are `Dot::Agent::Error` subclasses carrying their exit code, and the Launcher maps them: 2 mixed selectors, 64 usage, 65 `~/.agents` is a symlink, 66 nothing to link, 70 skills not built, 78 configuration, 130 interrupted.

## Profile

- A personal profile is a private git repository. `generate` creates it at `${XDG_CONFIG_HOME:-$HOME/.config}/dot-agent/profile/` by default, or in the DIRECTORY the user names.
- Layout: `README.md`, `.gitignore`, the marker `.dot-agent.yml`, `config/configuration.yml` (written by `configure`), `config/file-manifest.csv` (what is installed, see [decisions-on-file-manifest.md](decisions-on-file-manifest.md)), `config/source-commits.csv` (the commit of each repository), `config/AGENTS.md` (personal additions to the global instructions), `.dota.customizations.yml` (the answers `configure` saved), `context/`, `src/skills/`, `src/plugins/`, `src/hooks/` (scripts the hooks run), and an optional `justfile`.
- `src/skills/` and `src/plugins/` hold only what the owner adds. A profile never holds copies of the gem's bundled skills; those reach a machine through a `bundled: true` source, which the configuration includes, narrows or leaves out.
- `configure` offers small configurations for one language or one agent, which can be combined, minimal, curated (the complete one) and manual (an Inquirex question, a multiple choice, per kind of block of the complete one). Its questions come from `configuration.example.yml`, the gem's skills and `configuration.topics.yml`. A file of answers, or a whole configuration, drives it without a TTY. It needs no LLM.
- `generate` never writes over an existing profile: it refuses anything but an empty directory. `-n` writes nothing.
- The profile's git remote is the only shared state. A machine syncs by pulling the private profile repository, then running `install` for what is new or changed in the profile, `install --overwrite` for the commits another machine recorded, and `refresh` for what other repositories changed since. There is no Redis, database or service behind it.
- The gem keeps the provisioning engine, the generic global instructions, reusable skills, and neutral examples and templates. Context, preferences, the customized configuration, and private skills and plugins live in the profile.
- `install` resolves the profile from any working directory and installs from its working tree, with no confirmation. It warns in yellow when the configuration has uncommitted changes.
- Without a valid profile, `install` refuses and points at `local generate`; without a configuration, at `configure`; both before any side effect.
- After a successful run that left the profile with changes or unpushed commits, `install` offers to commit them (`Update my dot-agent profile`) and push to `origin`. `-y` accepts; `-n` and a run without a terminal print the two commands.
- The profile's configuration decides everything installed: the gem's bundled skills, the profile's private ones, and every executable.
- The skills about `dota` itself need no profile entry: `dot-agent`, which teaches an agent `dota` and the review labels, and one for each slash command (`/dota-generate`, `/dota-install`, `/dota-refresh`, `/dota-list`, `/dota-concept`, `/dota-sdlc`, `/github-complete`). Every `install`, whatever it selects, and `agents install` put them into `~/.agents/skills` and link them into the skills folder of every coding agent on the machine. An agent without them edits installed copies by hand. A skill of the same name that the profile brings wins, in `install` and `refresh` alike: what a person chose is never replaced by what the gem ships. Nothing is written through a symlink on the way to an agent's folder, because what it leads to is often somebody's repository.
- Sources are bundled (the gem's skills), remote (git or a command) or local (a path under the profile's `src/`). All of them install the same way: real files in `~/.agents`, then links into `~/.claude` and every agent's instructions file.

## Publishing a generated profile

- `local generate [REPO]` creates the local profile, commits it (`Start my dot-agent profile`) and publishes it as a private repository. It writes no configuration.
- The flow on a first machine is `gem install dot-agent`, `dota local generate`, `dota configure`, `dota install --dry-run`, `dota install`.
- A REPO that is `name` or `owner/name` is `git@github.com:OWNER/NAME.git`. A repository missing on github.com is created with `gh repo create github.com/OWNER/NAME --private`; then git adds `origin` and pushes. What happens when it exists is in [decisions-on-profile-setup.md](decisions-on-profile-setup.md).
- A REPO that holds a colon or starts with `/`, `./`, `../` or `~` is an address, and `origin` is what was typed. An address follows the rules of `local clone REPO`: no credentials, no leading `-`, no whitespace unless it is a path starting with `/`, `./`, `../` or `~/`.
- The repository is always private. There is no `--public` flag.
- dota never asks for, reads or stores a token. `gh` and git use the user's own credentials.
- `generate` asks before it pushes to, overwrites or clones a repository that exists, and creates a missing one without asking. It prints the address, that it is private, the number of files and the branch before it pushes. `-n` prints the plan and does nothing.
- Before anything is written it checks REPO (a name of at most 100 characters, 39 for the owner, or an address), git's identity, and what the repository holds. `-n` looks at no repository; it asks `gh` who the user is only when git's configuration does not say.
- An address that is a local path is made absolute before it is shown or used.
- dota sets no git identity and accepts none that git would guess: it asks git with `user.useConfigOnly`, before writing and again inside the new repository, and with none configured it stops and points at `git config --global`.
- A commit that git refuses (a hook, signing) removes the generated profile, so the same command can be run again. Only what the run made is removed: the profile and the parent directories created for it, or, for an empty directory that was there, its contents, and its mode is restored. A failed step or a signal before the commit does the same.
- Only an answer counts as one. Ctrl-D, Ctrl-Z, a closed terminal, a key that answers nothing and a key pressed before a yes-or-no question was shown are never a yes. The offer to commit and push keeps Yes as its default, which Enter or y accepts. When the input ends, `configure` stops with a usage error (64), and `install` prints the commit and push commands instead of running them.
- A failure after the commit keeps the profile and its commit, prints the one command to retry and exits 78. When `gh` already created the repository, that command adds `origin` and pushes instead of creating it again. A signal stops the child process, prints how to finish by hand and exits 130.
- No git dota starts inherits `GIT_DIR` or any other variable that ties git to one repository. `GIT_CONFIG_COUNT` (with its `KEY` and `VALUE` variables) and `GIT_CONFIG_PARAMETERS` stay: they carry the identity, `safe.directory`, credential helpers and `insteadOf` in containers and CI. git reads no `core.worktree` from them, so they cannot move the working tree. They can change a remote, as `~/.gitconfig` can (`remote.origin.pushurl`), so `local push` and the offer after `install` name the address the push goes to, credentials masked.
- Before dota runs git on the profile, or pulls a source, it asks git which repository it would use, and refuses unless that is the directory itself. `local generate` asks right after `git init`, because a git template can set `core.worktree`. A `.git` that is a link or a `gitdir:` file naming another directory's `.git` is refused too; a linked worktree, a submodule and a separate git directory pass. A damaged source checkout is reported, its installed skills stay, and `--refetch` clones it again.
- Every external command runs as an argument list, never through a shell, and anything printed masks credentials in URLs.

## Clone and configure

- `local clone REPO` clones the private profile repository into the profile directory, through a scratch directory and one rename.
- It runs git without a shell, as `git clone -- REPO DEST`, and rejects a `REPO` that starts with `-`.
- It never writes over anything: a non-empty directory, a file or a symlink at the destination is refused. An empty directory is reused.
- The directory is private to the user, mode 0700.
- A clone that is not a profile (no `.dot-agent.yml`, or no `config/configuration.yml`) leaves nothing behind and exits 78.
- It never touches credentials. An address that may hold a password or token is refused without being printed, a mistyped URL (`https:/token@host`) included. `Launcher` gives out only a `MaskedStream`, for STDOUT and STDERR, so everything dota prints has the passwords in its URLs masked, dry-cli's own errors included. An address given as `--profile` or DIRECTORY is refused without being printed, because a URL made into a path is no longer recognised as one.
- A symbolic link in place of the marker, the configuration or the `config` folder is refused.
- STDOUT stays empty.
- `configure --edit` opens the profile's `config/configuration.yml`; `configure` without it writes the file from one of the shipped configurations, offers the editor, then opens the context files and commits the ones the person wrote in.
- Without `--with` it uses `$VISUAL`, then `$EDITOR`. For a known editor that opens its own window and returns at once, it adds the flag that makes it wait (`--wait`, or `-f` for gvim) unless one is there, alone or inside a cluster such as `-nw`, or `--no-wait` is, because dota acts on what was saved when the editor ends.
- `--with` takes `vscode` (`code --wait`), `cursor` (`cursor --wait`), `vim`, `emacs` or `jetbrains`. `jetbrains` is the first of `rubymine`, `idea`, `webstorm` and `pycharm` found on `PATH`, run with `--wait`.
- After the editor exits it validates the file with both validators (the JSON schema and the Ruby parser). An invalid file stays as edited, and the command exits 78.

## Global instructions

- The installed file is `~/.agents/AGENTS.md`: the generic instructions plus the profile's additions. A profile section whose heading matches a generic one replaces it, with a warning.
- Each agent reads its own global instructions path, so each gets a relative symlink. The last one below is the path proposed in [agents.md #91](https://github.com/agentsmd/agents.md/issues/91), which is closed as completed; linking it costs nothing and covers an agent that adopts it:
  - `~/AGENTS.md`, `~/.claude/CLAUDE.md`
  - `$CODEX_HOME/AGENTS.md` (default `~/.codex`)
  - `~/.config/AGENTS.md` (Amp, which reads `$HOME/.config` and ignores `XDG_CONFIG_HOME`)
  - `~/.gemini/AGENTS.md` ([Antigravity](https://antigravity.google/docs/rules/), whose CLI, app and IDE read it, with any `GEMINI.md` beside it; it cuts off a rule file after 24,000 bytes)
  - `$XDG_CONFIG_HOME/opencode/AGENTS.md`, `$XDG_CONFIG_HOME/agents/AGENTS.md` (default `~/.config`); an empty or relative value counts as unset, per the XDG spec
- Missing parent directories are created. A real file where a link goes is moved aside as `<name>.backup.on.<YYYY-MM-DD>`, never on top of an earlier backup. Earlier backups are never touched.
- `--overwrite` saves an installed `~/.agents/AGENTS.md` that differs from the shipped one aside, dated, before replacing it. Copier and linker share one backup naming, `BackupName`.
- An `AGENTS.md` still exactly as an earlier `install` wrote it is updated when the profile's half changes. An edited one is a conflict.
- `-n` shows every link, even before `~/.agents` exists.
- Every path comes from one `Paths` value built from the environment (`DOT_AGENT_ROOT`, `AGENTS_DIR`, `CLAUDE_DIR`, `DOT_AGENT_RESOURCES`, `CODEX_HOME`, `XDG_CONFIG_HOME`, `GROK_HOME`, `PI_CODING_AGENT_DIR`) and `Dir.home`, so nothing below the CLI reads `ENV` or `Dir.home`.
- `pr-review-labels`, `setup-worktree`, `create-worktree` and `create-branch-name` stay standalone, ship in the gem, and `install` copies them to `~/.agents/bin`. `pr-review-labels` stays standard-library only and runs on Ruby 2.6.

## Configuration

- Source types: `skills`, `plugin` and `plugins` clone a repository; `command` runs `install:` and adopts the skills and bundles it wrote; `framework` runs `install:` the same way and adopts nothing, because a framework installs more than skills or plugins, wherever it likes. Filters, `path` and `adopt` are refused on a framework.
- `agents:` and `executables:` entries carry an `update:` line. Only `dota agents update` and `dota executables update` run it; `install` and `refresh` never do.
- The configuration is checked twice: by `configuration.schema.json` through json_schemer (editors and `config validate`), and by the Ruby parser in `Sources` (the messages `install` prints). Whatever one refuses the other refuses, and each new rule goes into both. What JSON Schema cannot say (Ruby's regular expressions, one name used twice, numbers JSON lacks), `ConfigurationSchema` checks after the schema. `check_spec.rb` holds the cases a person thought of, and `agreement_spec.rb` puts thousands of configurations made from the schema to both. A source for an agent that the `agents:` block lacks is valid: it is skipped and reported.
- A run removes only what the configuration no longer asks for. What it wanted and had to leave alone stays, so a run that mistakes its own work for somebody else's removes nothing. An edited plugin stays as it is, and its skills are linked from it, through the filters.
- A link or copy without a record counts as dota's own when it is exactly what the run would make.
- A failed installer or source does not stop `install` or `refresh`: the rest is assembled, copied and linked, then the run exits 1, naming what failed (`Sources#complete!`). Every `✗` line fails the run, with `-n` too, and nothing prints a `✗` without failing it: two skills with one name and a source that holds no skill or plugin are failures. What was left out on purpose is a note: a flag, a filter that leaves nothing, a `local:` folder still empty as the profile template has it. When a later step fails as well, the error names both.
- A plugin is copied like everything else: links resolved, `.git` left out. The old copy is renamed aside, the new one renamed in, then the old one deleted. A run starts by putting back what a killed one had set aside and removing its other leftovers (`Leftovers`); those of a run still going stay. The copy into `~/.agents` does the same, and notes in the work directory what it is about to write, so that a finished copy without its rows in the install record still counts as dota's.
- A source that failed removes nothing: what it installed before stays in the work directory and in `~/.agents`.
- A folder that holds a `.git` is never taken for dota's copy because its files match: it may be the user's clone, with unpushed work. It is named and left alone.
- When something else stands where a plugin goes, its skills are linked from the source instead. What no source and no record accounts for in the work directory is named and left alone.
- Every path in the work directory is spelled the way the filesystem spells it (`SafePath.real`), also before it exists. The record is saved before each checkout is moved into place and after each source, since nothing runs after a `kill -9`.

## Code conventions

- Value objects are `Data.define`; `Struct` only in `exe/pr-review-labels`, which must run on Ruby 2.6.
- State goes through accessors (private when internal); `@ivar` is assigned only in `initialize`.
- YARD on every module, class, method and attribute; `bundle exec yard stats --list-undoc` stays at 100%.
- dry-cli with one abstract base command, `CLI::Command`, holding the shared flags and helpers. Deliverables go to STDOUT; progress goes to STDERR through `Reporter`, one glyph line per step.
- Failures are exceptions, never result monads.
- Specs follow the `ruby-rspec-conventions` skill: `subject` first, then `let`; no local or instance variables; nested `describe 'when ...'` blocks that override one `let` each; one-line `it { is_expected.to ... }` and `its(:attr)` from rspec-its; `described_class`, never the constant; `instance_double` over `double`; `expect { }` only for raises and changes.
- SimpleCov enforces a 95% coverage floor on a whole-suite run, when `COVERAGE` is set (`just test-coverage`, CI). A single-spec run would always miss it.
- `package_spec` reads the installed copy of the owner's forbidden-identities file, `~/.agents/context/forbidden-identities.md`, or the file `DOT_AGENT_FORBIDDEN` names, and fails the build when the gem holds any name or address in it, also one wrapped over two lines in either file. It skips when there is no such file.

## Tooling

- `bundle exec rspec` and `bundle exec rubocop` both run from the root.
- RuboCop uses the skill template (relaxed.ruby.style, `rubocop-rake`, `rubocop-rspec`, new cops on) and a generated `.rubocop_todo.yml` for what autocorrect cannot fix.

## Integration test

- `bin/integration-test` (`just integration`) takes the built gem, not the checkout, through a user's whole life with dota, on two scratch home directories. CI runs it on Linux and macOS in a job of its own, with no secret. It writes only to a temporary directory.
- Nothing inside dota is stubbed. The sources are local git repositories, the profile is pushed to a local bare repository, and the agent and the executable are scripts the fixture configuration installs.
- Each step checks files on disk, their contents and exit statuses. After every step, each file the user made must still be there, byte for byte; a command that saves one elsewhere has its step say where.
- Every check must be able to fail. `integration/mutations.rb` lists, for each, an edit to the gem that breaks what it checks; `bin/integration-mutations` makes them one at a time in copies of the checkout, and fails when a check stays green or has no edit. It takes minutes, so it runs in a workflow of its own: weekly, on demand, and on the pull requests that change the integration test. People run it when they change a step. The ordinary specs check that each edit still finds the text it replaces, so a refactoring that moves such a line fails in its own pull request.
- `integration/clean_room.rb` builds and installs the gem for both this and `bin/smoke-gem`. A release runs both.

## Releasing

- To release: set the version, merge it, and run `rake release` (or `just release`, the same thing) on an up-to-date `main`. Type the MFA code when RubyGems asks. If anything fails before that, run it again.
- `bin/release` does it, in this order: ask RubyGems for the version, write `CHANGELOG.md` and commit that file alone, build the gem, push `main`, put the tag at HEAD, create the GitHub release, `gem push`. So the changelog, the tag and the gem belong to one commit. It runs no specs; CI ran them.
- A version is published once RubyGems has it, and at the start only that stops a release. When RubyGems cannot be reached it warns and goes on, because `gem push` refuses a duplicate itself.
- Until then a tag is only a name. `bin/release-tag tag` uses `v<version>` when it is at HEAD, and moves it there when it is not, here and on `origin`, saying from which commit to which. `bin/github-release` creates the GitHub release with generated notes, keeps one that exists, publishes one that is a draft, and stops when `gh` cannot tell.
- `main` is pushed as it is, never forced. On another branch only the tag is pushed, with a warning, and uncommitted changes are a warning too.
- `just release-check` is not part of a release: `just ci`, the gem build, `bin/smoke-gem` and `bin/integration-test` on that very file.
- `bin/smoke-gem` installs the built gem into a scratch `GEM_HOME` and runs `dota` and `pr-review-labels` from a clean environment with a scratch home, then removes everything it created. It fails, naming the version, when a higher dot-agent in the real gem directories would load instead, or when `dota` or `pr-review-labels` on its `PATH` is not the one the gem installed. CI runs it on Ruby 4.0. It also fails when somebody other than the owner could not read a file or folder of the gem, or run one of its executables.
- `CHANGELOG.md` is generated: `bin/changelog` (`rake changelog`) runs github_changelog_generator on this repository's issues and pull requests, with the version as the next release. Nobody writes entries by hand. The version's own tag is left out, because one from an earlier try would split the release in two. Without the generator, a network or a GitHub token, a release goes on with the file as it is. The generator is installed with `gem install github_changelog_generator` and is not in the Gemfile, so a release needs no `bundle install`. What breaks for a user is written in the README.
- The gem ships its `Rakefile`. Its tasks are the owner's usual ones (`clean`, `permissions`, `build`, `gem`, `doc`, `spec`) beside Bundler's, and `changelog`.
- `bin/build-gem` is the only way the gem is built, by a release, the tests and `rake build` alike. RubyGems packages the permissions of the files it is given, so the script builds from a temporary copy: 0755 for what git holds as executable, 0644 for the rest. It never changes the checkout, and prints RubyGems' warnings. `rake permissions`, which `rake build` runs first, opens the tracked files of the checkout to other users, all but `.env*`; files git does not track keep their permissions.
- Breaking changes go in the README under `## Latest Release: Backwards Compatibility`, once a release has any.

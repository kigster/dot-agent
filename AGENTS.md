# CLAUDE.md

This file guides coding agents (Claude Code, Codex, Pi and others) working in this repository. `CLAUDE.md` is a link to it.

## Skills to Activate Upon Start

- /unslop

## Skills to Activate when Writing Plans, Specs or Coding

- /superpowers:brainstorm
- /writing-plans
- /ruby-conventions, /ruby-rspec-conventions, /ruby-cli-tools

## What this repository is

The `dot-agent` gem. Its one CLI, `dota`, builds a machine's agentic environment from a personal profile (a private git repository at `${XDG_CONFIG_HOME:-~/.config}/dot-agent/profile`): it installs the coding agents and executables the file lists, assembles skills and plugins from the sources it names, copies them, the composed `AGENTS.md` and the profile's context into `~/.agents` as real files, then links `~/.agents` into `~/.claude`, and every agent's global instructions file (`~/AGENTS.md`, `~/.claude/CLAUDE.md`, Codex, Amp, opencode, `~/.config/agents`) to `~/.agents/AGENTS.md`.

A human runs it; coding agents never do. It never replaces a file or directory it did not copy, or one edited since, unless `--overwrite` asks, and then it saves the old one under `~/.agents/.backups` first. Conflicts are reported and skipped. Links are relative, so the tree survives a different `$HOME`.

The openlanes workflow (`.plans/`, the specialist agents) is a separate gem, [openlanes](https://github.com/kigster/openlanes), and is not developed here.

## Commands

Ruby 4.0 under rbenv: `eval "$(rbenv init -)"` before any Ruby command. Run `direnv allow .` after cloning or after editing `.envrc`, which puts `bin/` and `exe/` on `PATH`.

```bash
bundle install                    # install gems

just test                         # rspec, the whole suite, about 25 seconds
just test spec/dot/agent/paths_spec.rb      # one file
just test spec/dot/agent/paths_spec.rb:12   # one example, by line
just test-coverage                # rspec with SimpleCov; open coverage/index.html
just lint                         # rubocop, reports only
just format                       # rubocop -a, then mdformat on every *.md
just ci                           # lint + test-coverage, what CI runs
just integration                  # the built gem through every command, in throwaway homes
just lefthook                     # every pre-commit hook against the whole tree

exe/dota --help                 # the CLI from the checkout
just init my-dot-agent-config     # dota local generate [REPO], then configure
just doctor                       # dota install --dry-run
just install                      # dota install
just refresh                      # dota refresh
```

To try the CLI without touching your home directory, point `DOT_AGENT_ROOT`, `AGENTS_DIR`, `CLAUDE_DIR`, `HOME`, `CODEX_HOME`, `GROK_HOME`, `PI_CODING_AGENT_DIR` and `XDG_CONFIG_HOME` at scratch directories.

## Architecture

```mermaid
flowchart LR
  EXE[exe/dota] --> L[Launcher]
  L --> CLI[CLI registry, dry-cli]
  CLI --> S[Sources: assemble]
  CLI --> C[Copier: copy into ~/.agents]
  CLI --> K[Linker: link into ~/.claude]
  CLI --> H[Hooks: merge into each agent]
  CLI --> CS[ConfigurationSchema]
  CLI --> CN[Concept: explain dota, draw its flow]
  CLI --> G[Generator: create a profile]
  CLI --> CO[Checkout: clone a profile]
  CLI --> CF[Configure: write, or edit and validate]
  CLI --> PU[Publish: generate commits, pushes]
  CLI --> LO[Local: commit, push, pull]
  CLI --> PS[ProfileSync: install offers commit and push]
  LO --> PG[ProfileGit: the profile as a repository]
  PS --> PG
  PU -. block .-> G
  PU --> CO
  P[Paths] --> S & C & K
```

- **`exe/dota`** puts `lib/` on the load path (no Bundler, so a Gemfile in the user's directory cannot change which gems load) and calls `Dot::Agent::Launcher.new(ARGV).execute!`.
- **`Launcher`** runs the dry-cli registry with injected streams, points `$stdin` at its own input for the run, maps `Dot::Agent::Error` subclasses to exit codes, and exits only through `kernel.exit`. The streams it hands out are `MaskedStream`s, which mask the password of every URL printed; `masked_stream_spec` fails when code in `lib/` prints around them (`spec/support/output_guard.rb`).
- **`CLI`** (`lib/dot/agent/cli.rb`, commands under `cli/`): `concept explain`, `concept show`, `concept mermaid`, `local generate`, `local commit`, `local push`, `local pull`, `local clone`, `local remove`, `install`, `refresh`, `list`, `agents`, `executables`, `hooks`, `configure`, `config validate`, `examples`, `version`, `completion` (the order `dota --help` lists them in, under the headings its `group` lines declare). `concept` and `local` inherit `CLI::Group`, which lists their subcommands from the registry: a new `local` command is a class in `cli/local/` and one `local.register` line. `agents` and `executables` share `CLI::Tools`. A command parses flags and calls library objects; it holds no logic of its own. Every command inherits `CLI::Command`, which adds `--profile`, `-v` and the `paths` and `reporter` helpers.
- **`Concept`** (`concept.rb`, `concept/`): three facade methods. `explain` is `dota concept explain`: `Explanation` turns `docs/dota-explanation.adoc`, the only copy of the text, into Markdown (asciidown, its nested lists corrected by `ListIndentation`, code left as written by `CodeBlocks`), terminal text (`TerminalConverter`, a tty-markdown converter with a style per heading level, lines wrapped by `LineWrapper`, nested lists; it overrides private methods, so the gemspec pins tty-markdown exactly) or a PDF (asciidoctor-pdf); `Programs` hands a file to `open` or `xdg-open`, or text to `less -R`, both run through `Configure.attend`. asciidown 0.1.0 drops the text of a `Term:: text` line and breaks list items continued with `+`, so the document uses neither. A generated Markdown or PDF file stays in the temporary directory, because the viewer reads it after dota exits. With `-o FILE`, `Destination` writes the document instead: it refuses what it cannot write before anything is converted, and writes through `SafePath.write_atomically`. For `-o -` it calls `MaskedStream#write_verbatim`, because masking can change the bytes of a PDF; `masked_stream_spec` allows that call nowhere else. `show` is `dota concept show`: `Diagrams` draws every flowchart in `resources/concept/*.mmd`, in file name order, titled by its `%% title:` comment, at most 95 columns wide (a spec checks). Every box names its kind as a Mermaid class (`id[ label ]:::git`), one of `Kinds` (`dota`, `git`, `destructive`, `note`, `repository`), which holds the colours and the legend; the page repeats both, and `page_spec` compares them. `Heading` holds the colours of the headings, which are those of the page (`heading_spec` compares them). `Drawing` gives merbmaid marks of one width instead of labels, then writes the wrapped, centred text where the marks are, so all boxes are equally wide and merbmaid stays unmodified. A box may stand alone, but needs a label of one-column characters. Blank lines in a `.mmd` file separate branches that share no box. `mermaid` is `dota concept mermaid`: `Page` puts the same flowcharts (`Diagrams#flowcharts`), HTML-escaped, into `resources/concept/mermaid.html.erb`, which holds everything else: the style, Barlow Condensed with its licence, and the address and hash of one exact Mermaid 13 version on jsDelivr, in its single-file build, which the hash covers whole. Colours reach the charts through `--mermaid-*` CSS variables, so printing, which turns the always dark page to dark ink on white, draws nothing again. The page draws each branch by itself, so branches stack on a narrow screen, where the boxes are narrower too. It opens showing the sources and replaces them once Mermaid has drawn them. Its script has no specs, so look at the page in a browser, offline too, after changing it. `Library` loads each library where it is first used and turns a missing one into an `Error`; `concept_loading_spec` proves that loading the CLI loads none of them. A command named in a flowchart or in the document must dispatch (`concept/commands_spec`), except those the spec lists as pending. merbmaid is vendored in `vendor/merbmaid`, unmodified, and loaded by its absolute path.
- **`Generator`** (`generator.rb`): creates a profile repository from `resources/profile/` plus the schema: `git init`, the files, no configuration. It refuses anything but an empty directory. When a step fails or a signal arrives, `NewDirectory` puts the disk back: it removes the profile and the parent directories made for it, or empties a directory that was there and restores its mode. `Publish` uses it too, when the commit fails.
- **`Checkout`** (`checkout.rb`, `checkout/`): `dota local clone REPO` clones a private profile repository into the profile directory on a new machine. The clone lands in a hidden scratch directory beside the destination and is renamed into place only once `ProfileCheck` proves it is a profile; it never writes over an existing profile, never stores a credential (git uses the user's own), and `Shield` holds off signals while a failed clone is cleaned up.
- **`Configure`** (`configure.rb`, `configure/`): two facade methods, and `attend`, which runs a program on the terminal for `Concept` with the editor's signal handling. `write` is `dota configure`: `Walk` reads `--answers` (`AnswersFile`; a whole configuration is used as it is), settles the flow (`--flow`, the answers file, or the first question), takes a `Starting` configuration (`resources/configurations/<flow>.yml`) whole, or turns the complete one into `Blocks` (each source, each skill of the bundled source, each executable), asks about each through `Questionnaire` (Inquirex and tty-prompt; flows manual, curated, minimal; defaults from the saved `.dota.customizations.yml`, read by `Answers` and `Reading`), worded from `Topics` (`resources/configuration.topics.yml`), builds the configuration with `Shaper`, validates it with the schema and `Sources.validate`, writes it with `Writer` (backing up the old one under its `BackupName`), saves the answers, rewrites the tools section of the profile's AGENTS.md with `ToolNotes`, and offers the editor. Then `ContextFiles` opens each context template (`ContextFile`) in the editor and commits, through `ProfileGit#commit(only:)`, the ones the person wrote in. `edit` is `dota configure --edit`: it opens the configuration in an editor (`Editors`, `Resolver` and `Locator` choose and find one; `--with`, then `$VISUAL`, then `$EDITOR`), runs it through `Runner`, then `Validation` checks the saved file against the schema and with `Sources.validate_file`, the check `install` runs. An invalid file stays as the user left it, and `edit` commits nothing.
- **`Publish`** (`publish.rb`, `publish/`): `dota local generate [REPO] [DIRECTORY]` publishes the profile it creates as a PRIVATE repository, and asks nothing. Two public methods: `default_repo`, the name used without REPO (`dot-agent-$USER`), and `Publish.call(repo:, paths:, reporter:, dry_run:) { create the profile }`: it validates REPO, runs the preconditions, yields to the block (the `Generator`), commits, then creates the repository through `gh repo create OWNER/NAME --private --source DIR --remote origin --push`, or, for an address, runs `git remote add origin` and `git push -u origin HEAD`. Behind the facade: `Plan` (REPO, validated: a name or `owner/name` for GitHub, or an address, one holding a colon or starting with `/`, `./`, `../` or `~`; a local path is made absolute), `Preconditions` (git identity, `gh` signed in, repository absent), `Gh` (the `gh` CLI; dota never handles a token), `Committer`, `Pusher`, `Git` and `Command` (every program is an argument list, never a shell; a signal stops the child, TERM then KILL, and is waited for), `Result`, `Summary` (what is printed before the push), `Run` (the order of operations), `Recovery` (the one command that finishes a publication), and the error `Missing`. Exit codes: 64 usage (bad REPO, `gh` missing or signed out), 78 (repository exists, git has no identity, the commit, create or push failed; after a commit the profile stays and the retry command is printed), 130 (signal). It reaches `Checkout` only through three facade methods: `repository` (the address rules of `local clone REPO`), `redact` (mask credentials in what is printed) and `shield` (hold signals during cleanup).
- **`Local`** (`local.rb`, `local/`): `commit`, `push` and `pull`, one `Operation` each, behind `dota local`. `Commit` runs `ConfigurationCheck` (the checks of `config validate`) before git; `Pull` refuses local changes.
- **`ProfileGit`** (`profile_git.rb`): the profile as a git repository, for `Local` and `ProfileSync`: `repository?`, `changes`, `changed?`, `origin?`, `unpushed?`, and `commit`, `push`, `pull`. Before anything runs, `OwnRepository.verify!` asks git which repository it would use, and raises unless that is the profile; `Sources::Fetcher` and `Listing` ask the same about a checkout, and `Generator` right after `git init`. `commit` refuses unresolved conflicts and nested repositories (`committable!`, which the dry run calls too); `pull` is a fetch and a fast-forward that replaces no ignored file, refused before the first commit (`pullable!`). A failure names the git command to run by hand.
- **`GitEnvironment`** (`git_environment.rb`): the variables that tie git to one repository (`GIT_DIR` and the rest of `git rev-parse --local-env-vars`, except `GIT_CONFIG_COUNT` and `GIT_CONFIG_PARAMETERS`, which carry settings). `Sources::Runner`, `Publish::Command` and `Checkout::Git` remove them from every program they start; a new place that starts git must too.
- **`ProfileSync`** (`profile_sync.rb`): after `install`, when the profile has uncommitted changes or commits `origin` lacks, asks (tty-prompt) to commit them as `Update my dot-agent profile` and push; `-y` accepts, and `-n`, no terminal or an input that ends prints the two commands.
- **`TerminalPrompt`** (`terminal_prompt.rb`): the prompt for every question, from `CLI::Command#prompt`; never build a bare `TTY::Prompt`. tty-prompt takes the default answer on Ctrl-D, Ctrl-Z and a closed terminal. Here they raise `EOFError` (`PromptInput`), and a yes-or-no question ignores keys pressed before it was shown. `cli/questions_spec` tries the keys on a pseudo-terminal (`spec/support/terminal_session.rb`); add each new question to it.
- **`Sources`** (`sources.rb`, `sources/`): finds the profile (`ConfigurationFile`, which refuses a missing profile, naming `generate`, or a missing configuration, naming `configure`, before anything runs; `profile!` accepts a profile with no configuration yet, for `configure`), reads and validates its configuration, installs agents and executables, clones or runs each source into `~/.local/share/dot-agent/.sources`, and builds `skills/` and `plugins/` there.
- **`Selection`** (`selection.rb`): which parts a run covers, from `install --[no-]skills --[no-]plugins --[no-]agents-md`. Copier and Linker ask it `include?`; nothing else reads those flags.
- **`Copier`** (`copier.rb`, `copier/`): copies `resources/config/AGENTS.md` merged with the profile's `config/AGENTS.md` (`Instructions`, `Sections`; to `~/.agents/AGENTS.md`), the profile's `context/`, the assembled `skills/` and `plugins/`, and `resources/bin/*` plus `exe/pr-review-labels` into `~/.agents`, resolving every symlink. `Provenance` is its view of the `InstallRecord`: only an item recorded and unchanged is updated or, when its source is gone, removed. `install` leaves an installed skill or plugin as it is, except those of `local:` sources (`following:`); `refresh` passes `update: true`.
- **`Hooks`** (`hooks.rb`, `hooks/`): `dota hooks`. Seven facade methods: `parse` (the `hooks:` section, called by `Sources::Configuration`), `matcher?` (for `ConfigurationSchema`, because the schema's `format: regex` lets some broken ones through), `install`, `remove` (take back everything it added; it needs no profile), `installed` (one line per thing `remove` would take), `edited` (one per thing a person changed, which it leaves) and `left_running` (one per hook that stays and runs something in a directory; `Leftovers`). `Installation` picks a `Target` per agent, `Scripts` turns `script:` into an absolute command, `Dialect` lists what one agent understands and `Translation` drops the rest and says so, and a `Destination` plans a `Change` before anything is written: `SettingsFile` merges into JSON the agent also writes (`Document`; `Edits` finds the hooks a person changed, so none is added twice), `PluginFile` owns a file `PluginSource` assembles from `resources/hooks/*.ts`. `Record` (`~/.local/share/dot-agent/hooks.json`, never in the profile) holds a `Claim` per file, saved before the write, so an interrupted run leaves no hook without an owner. No hook is ever run.
- **`Linker`** (`linker.rb`, `linker/`): links every agent's instructions file to `~/.agents/AGENTS.md` (`Instructions`), links `~/.agents` into `~/.claude`, and prunes dangling links. It installs nothing; every executable comes from the profile's `executables:`.
- **`FileManifest`** (`file_manifest.rb`, `file_manifest/`): `config/file-manifest.csv` in the profile, every file the profile installs with its SHA-256 and source, shared by all machines. It decides nothing. `Table` reads it, accepting what git's `union` merge leaves and refusing conflict markers; `Listing` updates it after a copy, changing only the rows of what this run wrote, so that machines that differ do not undo each other's; `Report` prints the warnings; `Ignored` finds the files the profile's git ignores; `Writer` writes it and the `.gitattributes` rule. The source of each skill comes from `Sources::Assembly`, which `Sources#install` returns.
- **`InstallRecord`** (`install_record.rb`, `install_record/`): what `dota` installed on this machine, `~/.agents/.dot-agent-installed.csv`: a `Row` per file (path from the home directory, SHA-256, and `written_by`: `unknown` when `dota` found the file and did not write it, so that it is moved to `.backups` and never deleted; ask `adopted?(path)`) and per link (path, target). Copier and Linker add to it; nothing else decides what may be replaced or deleted. `Table` refuses a malformed file whole, and `Places` says which paths may be acted on. Ask `installed?(path)` ("did dota install this path?", edited or not) before touching a skill or plugin, and `unchanged?(path)` before replacing one.
- **`Removal`** (`removal.rb`, `removal/`): `dota local remove`, which takes what `dota` installed off the machine. `SavedWork` refuses unless `origin` can give everything back (it fails closed): it asks `origin` for its commits and tags, then `Strays` compares every file with what a `FreshClone` of HEAD would hold, without writing one out; `Plan` lists what goes and what stays, `InstalledHooks` takes out what `dota hooks` added through `Hooks#remove`, `Eraser` checks each file and link again before deleting it, and `Profile` is set aside, compared again and deleted last, so a stopped run can be repeated.
- **`BackupName`**: the dated name (`<file>.backup.on.<YYYY-MM-DD>`, then `-2`, `-3`) a file is saved under before the copy and link steps and `Sources::Fetcher` replace it.
- **`SafePath`**: the containment checks every destructive step goes through: relative names only, no link at a root or on the way, no link out of a checkout.
- **`Paths`**: every directory, resolved once from `ENV` and `Dir.home` (`CODEX_HOME`, `XDG_CONFIG_HOME`, `GROK_HOME` and `PI_CODING_AGENT_DIR` included). Nothing else in `lib/` reads `Dir.home`, and code that reads the environment (`Reporter`, `Copier::PathHint`, `Configure`, `Configure::Resolver`, `Concept`, `Sources::Runner`, `CLI::Command#paths`) takes it as an injectable argument that defaults to `ENV`, so specs pass their own.
- **`Reporter`**: progress lines on STDERR. STDOUT carries only deliverables (`concept`, `list`, `agents list`, `executables list`, `examples`, `version`, `completion`).
- **Errors**: nothing in `lib/` calls `exit`. Raise an `Dot::Agent::Error` subclass; its `exit_code` is the status (1 any other failure, among them an `install` or `refresh` that printed a `✗` line: each one fails the run, and `Reporter#bad` counts them, 2 `--x` mixed with `--no-y`, 64 usage, 65 `~/.agents` is a symlink, 66 nothing to link, 70 skills not built, 78 configuration, 130 interrupted).

Zeitwerk loads `lib/dot/agent/**`, so a file's path must match its constant, and a file defines one constant. `lib/dot-agent.rb` exists only so `require "dot-agent"` works.

### Repo layout

| Path                                  | What it is                                                                                                         |
| :------------------------------------ | :----------------------------------------------------------------------------------------------------------------- |
| `exe/dota`                            | The CLI                                                                                                            |
| `exe/pr-review-labels`                | Standalone label tool, standard library only, must run on Ruby 2.6; a gem executable and copied to `~/.agents/bin` |
| `lib/dot/agent/`                      | The library, behind the `Dot::Agent` module in `lib/dot/agent.rb`                                                  |
| `resources/`                          | Everything that gets installed, shipped inside the gem                                                             |
| `resources/config/AGENTS.md`          | Generic instructions; the profile's are appended, installed at `~/.agents/AGENTS.md`                               |
| `resources/profile/`                  | The template `generate` copies into a new profile                                                                  |
| `resources/skills/`                   | Skills authored in this repo, folded into the assembled `skills/` by `Sources`                                     |
| `resources/hooks/`                    | The TypeScript of the generated plugins: `runtime.ts`, shared, and one adapter per agent                           |
| `resources/bin/`                      | `setup-worktree`, `create-branch-name` and `create-worktree`, copied to `~/.agents/bin`                            |
| `resources/configuration.example.yml` | The complete configuration, whose blocks `configure` walks; [CONFIGURATION.md](CONFIGURATION.md) documents it      |
| `resources/configurations/`           | The small starting configurations, one file per `--flow` value                                                     |
| `resources/configuration.schema.json` | Its JSON schema                                                                                                    |
| `resources/concept/`                  | Mermaid flowcharts for `concept show` and `concept mermaid`, and the page of the latter                            |
| `resources/configuration.topics.yml`  | What `configure` says about each configuration and block, and each agent's `exists` and `installer` lines          |
| `spec/`                               | RSpec; `spec/support/aruba.rb` runs the CLI in-process                                                             |
| `integration/`                        | The integration test: `clean_room.rb` (shared with `bin/smoke-gem`), and the steps in the order `journey.rb` lists |
| `docs/`                               | Decisions, plans and notes for people; only `dota-explanation.adoc`, which `concept explain` prints, ships         |
| `vendor/merbmaid/`                    | A copy of the gem that draws the flowcharts; its README says how to update it                                      |

## Conventions

- **Every change ends green, and ends in a pull request.** Run `just lint` and `just test` before calling a change done, and fix what they report. Then open a pull request and verify it exists: `gh pr list` printing nothing means the work is not submitted, whatever `git push` said.
- **Specs run the CLI in-process.** Use Aruba with `run_command_and_stop(..., fail_on_error: false)` and `have_exit_status`. Never spawn `exe/dota` from a spec. Build real directories in temp dirs; never mock the filesystem. `spec_helper` loads `rspec-its`; follow `/ruby-rspec-conventions` (`subject` first, `let`, no local or instance variables, one-line `it { is_expected... }`).
- **Specs run git only through `HermeticGit`** (`spec/support/hermetic_git.rb`): it ignores the developer's global configuration, signs nothing, runs no hooks and raises on failure. `spec/hermetic_git_spec.rb` parses every spec with Prism (`spec/support/git_guard.rb`) and fails when one runs git any other way. `spec_helper.rb` also points `GIT_CONFIG_GLOBAL` at the null device and sets `GIT_CONFIG_NOSYSTEM` for the whole suite.
- **A new command gets a step in the integration test**: write `integration/steps/<name>.rb`, name it in `STEPS` in `integration/journey.rb`, and assert on the files on disk. Give each check an edit in `integration/mutations.rb` that breaks it, and run `just integration-mutations`: a check that stays green tests nothing. The integration test is the one place that runs the built gem as a separate process, besides `bin/smoke-gem`.
- **Coverage floor is 95%**, and `bundle exec yard stats --list-undoc` must stay at 100%: YARD on every class, method and attribute.
- **`Data.define` for value objects**; private `attr_reader`s rather than `@ivar` outside `initialize`. `exe/pr-review-labels` is the exception: Struct, Ruby 2.6.
- **The configuration has two validators that must agree.** `resources/configuration.schema.json` (JSON Schema 2020-12, read by editors and `config validate`) and `Sources` in Ruby (the messages a person reads). `spec/dot/agent/sources/check_spec.rb` feeds the same bad configurations to both, and `agreement_spec.rb` thousands more, made from the schema's own keys, and compares the keys each of them knows. Add a key to one and the spec tells you about the other. Hook events and keys live in `Hooks::Vocabulary`, and what each agent runs in `Hooks::Dialect`, from that agent's documentation. The schema uses 2020-12 for `unevaluatedProperties`, the only way to reject a misspelled key while admitting the keys a `oneOf` branch validated.
- **Nothing personal ships.** The gem is public: no personal instructions, context, email or home path goes under `resources/`, and `package_spec` checks the built artifact. Personal material lives in a profile.
- **`skills/` and `plugins/` are generated.** Add a source to the configuration and run `dota install`; never install a skill by hand. Anything installed outside that path has no record of where it came from.
- **Concurrency safety.** Several agent sessions may share this checkout. Claim files with `alock acquire <path> "<reason>"` before writing (narrowest scope), release with `alock release-all` at session end. Prefer a worktree for anything longer than a few minutes.
- **Real names and emails** never appear as placeholders in code, docs, specs or fixtures. Use `Alan Turing <alan.turing@manchester.edu>`. The names that must never appear are in the owner's profile, `context/forbidden-identities.md`; `spec/dot/agent/package_spec.rb` reads that file (or `$DOT_AGENT_FORBIDDEN`) and fails the build when the gem holds any of them.
- **Commit messages**: imperative mood, subject of 50 characters or fewer, no period; a body only for non-trivial changes, explaining what and why, 30 lines at most; one conceptual change per commit.
- **No co-author trailers**: never add `Co-Authored-By:` or `Claude-Session:` lines to a commit message or a pull request body.
- **Prose** follows `/unslop` as you write: no em dashes, no puffery or hedging, active voice, plain words. Decision documents hold the current decision only; rewrite an entry in place rather than marking it superseded.
- **CLI flags** name their action: `--overwrite`, `--refetch`, never `--force`. A command does its work when run; `-n` / `--dry-run` previews.

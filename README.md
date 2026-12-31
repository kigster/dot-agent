# dot-agent

[![Ruby](https://github.com/kigster/dot-agent/actions/workflows/main.yml/badge.svg)](https://github.com/kigster/dot-agent/actions/workflows/main.yml) ![Coverage](docs/badges/coverage_badge.svg) [![Gem Version](https://badge.fury.io/rb/dot-agent.svg)](https://badge.fury.io/rb/dot-agent)

______________________________________________________________________

> [!IMPORTANT]
> If you run `dota concept explain -p` it will generate and open a PDF explaining how the gem works. You can also run `dota concept show` or `dota concept mermaid` to see the graphical representation of the workflow.
>
> Finally, the official site for this tool is <https://dota.gent>.

______________________________________________________________________

`dot-agent` ships an opinionated configuration for coding agents, plus some skills of its own. Everyone who uses it is expected to make that configuration their own. Four commands get there, each with one job:

```bash
dota local generate # create your profile, a private repository, and publish it
dota configure      # choose what it installs, from a small configuration or part by part
dota install        # install it on this machine
dota refresh        # later: move every source to its newest commit, update what is installed
```

## Latest Release: Backwards Compatibility

> [!WARNING]
> <details>
> <summary><h4>Breaking changes since 1.0.1</h4></summary>
>
> **Breaking changes between 1.1.1 → 1.2.0**
>
> - `dota local generate NAME` sets `origin` to `git@github.com:OWNER/NAME.git`. It used to follow the protocol `gh` is set to, often https. Without an ssh key on GitHub, pass the https address instead of a name.
> - The owner of a bare NAME is `git config github.user`, then `git config user.username`, then the account `gh` is signed in as. It used to be that account always.
> - `dota local generate` asks before it pushes to a repository that exists. With nobody at a terminal, such as in a script, pass `-y`; without it, the command exits 64. On a host other than github.com nobody can tell whether a repository is public, so `-y` is not enough there and the command exits 78.
> - An address with no repository behind it is refused before anything is written, unless it is on github.com, where the repository is created.
> - `dota local generate ADDRESS` refuses a public or internal repository on GitHub and exits 78, with `-y` too. It used to push there. When `gh` is missing or not signed in, `dota` cannot tell whether a repository on github.com is public, so a script exits 78 there even with `-y`: run `gh auth login` first.
> - `dota local push` and `dota local pull` exit 78 when `origin` dropped commits your profile still has, as after a reset and a force-push on another machine. `push` used to publish them again, and `pull` said the profile was up to date. The message has the command to drop them here and the one to publish them again.
> - The first command that looks into a git repository installs the `rugged` gem, which takes about a minute to compile. Without `cmake` or a network `dota` goes on with `git`.
>
> **Breaking changes between 1.0.1 → 1.1.0**
>
> Commands:
>
> - `dota generate` is now `dota local generate`, and `dota checkout` is now `dota local clone`. The old names are gone.
> - `dota configure --flow custom` is now `--flow manual`. Without `--flow`, `dota configure` first asks which configuration to start from, and no longer starts with a question about each block.
> - `dota agents` and `dota executables` print their list on STDOUT instead of STDERR. They exit 64 for `--reinstall` without `install` and for `-n` with `list`, and 78 when you name an entry that has no `installer:` or `update:` line to run.
> - `DOT_AGENT_ROOT`, `AGENTS_DIR`, `CLAUDE_DIR` and `DOT_AGENT_RESOURCES` must be absolute paths. A relative one exits 64, and an empty one counts as unset.
> - `dota local clone` refuses an address with white space in it, unless it is a path, and a repository whose `config` folder is a symbolic link. `--profile` refuses a URL.
> - `dota install` and `dota refresh` exit 1 when an installer or a source failed, after installing everything else. They used to exit 0. Two skills with one name, a source that holds no skill or plugin, and a filter that takes longer than a second count as failures.
> - `dota install` no longer updates an installed skill or plugin that comes from another repository, a command or the gem; run `dota refresh`. It still installs what is not there yet, and what your profile holds itself (`AGENTS.md`, `context/`, `local:` sources) still follows on every `install`.
> - `dota install` and `dota install --refetch` no longer bring new commits of your `repo:` sources, new skills included. They use the commits in the profile's new `config/source-commits.csv`; the first run records the ones you have. `dota refresh` moves them.
>
> Installed files: `~/.agents/.dot-agent-installed.csv` replaces `~/.agents/.dot-agent-copies.json`, and nothing is migrated. The first `dota install` records every copy that still matches its source and leaves any other as it is; `dota install --overwrite` replaces those and saves the old ones under `~/.agents/.backups`.
>
> Your `config/configuration.yml`: `dota install` and every other command that reads it now exit 78, before they change anything, for what `dota config validate` refuses. Run that command to see what yours has:
>
> | Refused now                                                                                                                       | Write instead                                            |
> | :-------------------------------------------------------------------------------------------------------------------------------- | :------------------------------------------------------- |
> | `agents:`, `executables:` or `sources:` with nothing after it, such as when its last entry is commented out                       | `agents: []`, or leave the key out                       |
> | An empty file                                                                                                                     | `dota configure`, or `{}` to install nothing             |
> | `installer:`, `exists:`, `update:`, `adopt:`, or a source's `agents:` or `exclude_agents:`, with nothing after it                 | Give it a value, or drop the key                         |
> | A command line or a `repo:` that is blank or not text                                                                             | Give it one, or drop the key; a source needs its `repo:` |
> | `adopt: skills`                                                                                                                   | `adopt: [skills]`                                        |
> | `name: Claude Code`, `name: "@scope/pkg"`: white space or a `/` in the name of an agent or executable, or in a source's `agents:` | One word, such as `claude`                               |
> | One name used twice under `agents:` or under `executables:`                                                                       | One entry for each name                                  |
> | The same agent twice in a source's `agents:`, or the same word twice in `adopt:`                                                  | Name it once                                             |
> | A filter with an empty pattern, such as `include_skills: ""`                                                                      | A pattern, or drop the key                               |
>
> </details>

## The problem

Every coding agent keeps its own copy of the same things. Claude Code, Codex, Amp and opencode each look for global instructions, skills and plugins in a different directory, and the skills worth having are scattered across dozens of git repositories and marketplaces. Installing them by hand works on one machine for one agent. On the second laptop, or the third agent, the copies drift: a skill is updated in one place and stale in another, nobody remembers which repository a skill came from, dropping a source leaves its skills behind, a script that syncs the directories overwrites the skill you edited, and your personal instructions end up mixed into tools you meant to share.

## The solution

`dot-agent` builds the whole agentic environment of a machine from one personal profile: a private git repository holding a single YAML configuration, your own instructions and context, and any skills you write yourself. `dota install` installs the coding agents and the executables they rely on, fetches every source the configuration names, keeps only the skills and plugins you selected, and copies them into `~/.agents` as real files with a record of where each came from. It then links every agent's instructions file to one `~/.agents/AGENTS.md`. Clone the profile on another machine, run `dota install`, and that machine matches. Anything you added to `~/.agents` by hand is left alone; only `--overwrite` replaces it, after saving a copy.

A source rarely needs to be installed whole. This extract from a profile's `config/configuration.yml` takes three families of skills and one single skill from Google's repository, two skills from a Ruby marketplace for Claude only, and every skill the gem ships except one:

```yaml
sources:
  - name: google-cloud-data
    type: skills
    repo: https://github.com/google/skills
    path: skills/cloud
    include_skills: /\A(bigquery-|dbt-|datalineage-|google-cicd-pipeline-design\z)/

  - name: ruby-marketplace
    type: skills
    repo: https://github.com/hoblin/claude-ruby-marketplace
    path: plugins
    include_skills: /\A(rspec|activerecord)\z/
    agents: [claude]

  - name: bundled
    type: skills
    bundled: true
    exclude_skills: /\Apython-conventions\z/
```

Tighten a filter or delete a source, and the next `dota install` removes the skills it installed before and no longer installs.

`dota` is for the person who sets up the machine. Your agents read what it installed, and run it when you ask them to, through the [slash commands](#the-skills-about-dota-itself) it gives them.

It belongs to a set of three gems:

- **dot-agent** (this one) installs and syncs the agents, skills and plugins.
- **[openlanes](https://github.com/kigster/openlanes)** drives a team of specialist agents over a project's `.plans/` folder, from spec to reviewed pull request. It never merges.
- **[agent-lock](https://github.com/kigster/agent-lock)** gives agents advisory file locks (`alock`), so several can work in one checkout without overwriting each other.

## Install

```bash
gem install dot-agent   # Ruby 4.0 or newer

dota local generate     # creates the profile repository in the profile folder
                        # and publishes it to your GitHub account as the private
                        # repository dot-agent-$USER

dota configure          # asks which of the shipped configurations to start from,
                        # then writes yours

dota install --dry-run  # see what it would do
dota install            # do it, then offer to commit and push the profile
dota refresh            # later: move every source to its newest commit, update what is installed
```

The command is `dota`. The gem also puts `pr-review-labels` on your `PATH`, a standalone helper that sets review-verdict labels on a pull request, or marks a pull request or an issue `completed` or `merged`.

The first command that looks into a git repository installs one more gem, [rugged](https://github.com/libgit2/rugged), which lets `dota` read repositories without starting `git` each time. It is compiled, which takes about a minute, once, and needs `cmake`. Without it `dota` works the same, only slower. A dry run never installs it.

On another machine, clone your profile instead of generating one:

```bash
# clones it into ${XDG_CONFIG_HOME:-~/.config}/dot-agent/profile
dota local clone git@github.com:you/my-agent-profile
dota install
```

> [!WARNING]
> `install` runs the installers your configuration lists, often `curl … | sh`. Read the file before you run it. `install` itself never deletes anything `dota` did not copy without saving it first, but the installers may.

## Usage

We strongly recommend that you run `dota concept mermaid` or `dota concept show` to understand the flow and how everything is wired together.

| Command                                  | What it does                                                                                                                      |
| :--------------------------------------- | :-------------------------------------------------------------------------------------------------------------------------------- |
| `dota concept explain [OPTIONS]`         | Explain in words what `dota` does: on the terminal, as Markdown or PDF in your own viewer (use -m or -p flags), or in a file (-o) |
| `dota concept show`                      | Draw how you use `dota`, from a new machine to leaving, as boxes and arrows                                                       |
| `dota concept mermaid`                   | Open the same flowcharts in your browser, drawn by Mermaid                                                                        |
| `dota concept sdlc`                      | Open the review cycle in your browser, from an issue to the merge, with the labels of `pr-review-labels`. Alias `lifecycle`       |
| `dota local generate [REPO] [DIRECTORY]` | Create your profile, a private git repository, and publish it to REPO, by default `dot-agent-$USER`. Alias `g`                    |
| `dota local commit [-m MESSAGE]`         | Run the `config validate` checks, name what looks like a secret, then commit every change in the profile. Alias `c`               |
| `dota local push`                        | Push the profile's commits to `origin`. Alias `p`                                                                                 |
| `dota local pull`                        | Bring the profile up to date with `origin`; stops for changes of yours                                                            |
| `dota local clone REPO`                  | Clone your private profile repository into the profile directory. Alias `l`                                                       |
| `dota local gather [OPTIONS]`            | Copy the skills and plugins you had before `dota` into your profile, so `install` puts them on every machine                      |
| `dota local purge [OPTIONS]`             | Remove the skills and plugins `dota` did not install, agent by agent, after asking                                                |
| `dota local remove`                      | Remove what `dota` installed on this machine, its links, its hooks and the local profile. Alias `r`                               |
| `dota install`                           | Install the agents and executables, assemble skills and plugins, copy into `~/.agents`, link into `~/.claude`                     |
| `dota refresh`                           | Move every source to its newest commit, update the skills and plugins in `~/.agents`, relink. Runs no installers                  |
| `dota list`                              | Show every source, its commit, how it is narrowed, and what it installed                                                          |
| `dota agents [VERB] [NAME…]`             | `list` (default) what is here, `install` what is missing, or `update` with each entry's `update:` line                            |
| `dota executables [VERB] […]`            | The same, for the `executables:` block                                                                                            |
| `dota hooks [AGENT…]`                    | Install the hooks the configuration declares into each coding agent                                                               |
| `dota configure [--edit] [OPTIONS]`      | Write the profile's configuration from one or more that the gem ships; `--edit` opens it in your editor                           |
| `dota config validate [FILE]`            | Check the profile's configuration (or FILE) against the JSON schema and the installer's own checks                                |
| `dota examples`                          | Print the example configuration                                                                                                   |
| `dota version`                           | Print the version                                                                                                                 |
| `dota completion bash\|zsh`              | Print a shell completion script                                                                                                   |

Every command that changes your profile, your configuration or what is installed takes `-n` / `--dry-run`. `dota concept explain --markdown`, `--pdf`, `dota concept mermaid` and `dota concept sdlc` have no such flag: each writes one file, to a new temporary directory to open it, and `explain` to the FILE you name with `-o` instead. Every command takes `--help`, and every command but `completion` takes `--profile DIR` and `-v` (full backtrace on failure).

For shell completion, add one line to your shell's startup file:

```bash
eval "$(dota completion zsh)"    # ~/.zshrc, after compinit
eval "$(dota completion bash)"   # ~/.bashrc
```

### Seeing how it fits together

```bash
dota concept show                           # the whole flow, as boxes and arrows
dota concept mermaid                        # the same flowcharts, in your browser
dota concept explain                        # what a profile is and what each step does, in words, at most 95 columns wide
dota concept explain --less                 # in less
dota concept explain --markdown             # in your default Markdown application
dota concept explain --pdf                  # in your default PDF viewer
dota concept explain --pdf -o dota.pdf      # save the PDF and open nothing
dota concept explain --markdown -o dota.md  # save the Markdown
dota concept explain --markdown -o -        # to STDOUT, for a pipe
```

`--text` (the default), `--less`, `--markdown` and `--pdf` exclude each other: two of them exit 64. Text and drawings go to STDOUT, without colour when it is not a terminal or `NO_COLOR` is set. In the drawings the colour of a box says what it is: a `dota` command, one that runs git, a destructive one, a note or a repository. The Markdown, the PDF and the Mermaid page are written to a temporary directory and stay there, since your viewer reads them after `dota` has exited.

`-o FILE` (`--output`) writes the document to FILE instead and opens nothing. Without `--markdown` or `--pdf` it writes plain text. A file that exists stays as it is unless you pass `--overwrite`, and a run that fails or is stopped leaves no half-written file. `-o -` writes to STDOUT, but not a PDF to a terminal. `-o` with `--less`, and `--overwrite` without `-o`, exit 64.

The page loads one exact version of [Mermaid](https://mermaid.js.org) from cdn.jsdelivr.net, and the browser refuses it if its hash differs. Without a network the page shows the source of each flowchart and says why.

### Generating a profile

```bash
dota local generate                                      # the private repository dot-agent-$USER under your GitHub account
dota local generate my-dot-agent-config                  # git@github.com:YOU/my-dot-agent-config.git, created private when it does not exist
dota local generate my-org/my-dot-agent-config           # under an organization you belong to
dota local generate https://github.com/you/profile.git   # the same over https, for a machine without an ssh key
dota local generate git@git.example.com:you/profile.git  # a repository that exists on another host
dota local generate ~/backups/profile.git                # a path starts with /, ./, ../ or ~
dota local generate my-dot-agent-config ~/src/me         # somewhere else; pass --profile ~/src/me to every command after
dota local generate my-dot-agent-config -n               # say what it would create, commit and push; touch nothing
```

`generate` leaves you with a baseline profile in `~/.config/dot-agent/profile` and the same commit in a private repository, set as its `origin`: `git init`, the files of the gem's profile template, the schema, one commit (`Start my dot-agent profile`), and a push. It writes no configuration; its last line names the next step, `dota configure`.

It looks at REPO before it writes anything, and what it finds decides what happens:

| REPO                                        | What `generate` does                                                                                       |
| :------------------------------------------ | :--------------------------------------------------------------------------------------------------------- |
| Does not exist, on github.com               | Creates it, private, with `gh repo create github.com/OWNER/NAME --private`, and pushes                     |
| Does not exist, on another host             | Stops: create it there first                                                                               |
| Exists and is blank                         | Asks, then pushes. `-y` agrees when it is private or on this machine                                       |
| Exists and holds a `dota` profile           | Asks whether to clone it to this machine. `-y` agrees                                                      |
| Exists and holds something else             | Asks whether to overwrite its default branch with a force push. No is the default, and `-y` does not agree |
| Exists on GitHub and is public, or internal | Stops, and prints the command that makes it private                                                        |

When the profile directory exists already:

- A profile is published as it is, so a run that could not push is finished by the same command. When REPO holds it already, `generate` says so and changes nothing. When its `origin` is another repository, `generate` stops.
- Anything else is refused and left alone, unless it is an empty directory.

The rest of the rules:

- It creates the directory private to you (mode 0700). It copies none of the gem's skills; those install through the profile's `bundled: true` source.
- The repository is always private. There is no `--public`.
- The owner of a bare NAME is your GitHub username: `git config github.user`, then `git config user.username`, then the account `gh` is signed in as. When none of them says, or git's setting cannot be a username, it exits 64 and asks for `USER/REPO`. `user.name` and `user.email` are never read for this.
- Creating a repository on GitHub, and telling whether one is public, takes the GitHub CLI, signed in (`gh auth login`). When `gh` does not answer about a repository git can read, or it is on another host, where nobody can tell, you are asked, with the reason, and `-y` does not agree. A name your ssh configuration has for github.com counts as github.com. `dota` never asks for, reads or stores a token; `gh` and git use your own credentials. An address with a password or token in it is refused, as with `clone`. A path on this machine is made absolute first (a relative one would be read from inside the profile directory), so what it prints is what is pushed to.
- When git's configuration (`pushurl`, `pushInsteadOf`) would send the push to a repository other than the one it looked at, it stops.
- An overwrite replaces the default branch, and only while it is where it was when you were asked. Other branches and tags stay.
- Without REPO the name is `dot-agent-$USER`; when `USER` is unset, or makes no valid name, it exits 64 and asks for a name. To choose a DIRECTORY and keep the default name, pass `--profile DIR`.
- A REPO name is `name` or `owner/name`: letters, digits, `.`, `_` and `-`, at most 100 characters (39 for the owner). A name ending in `.git` is refused: it is a path typed without `./`.
- git must have a `user.name` and `user.email` configured; `generate` never sets one and never lets git guess `login@hostname`. Without them it stops before writing and says how to set them. If the commit itself is refused (a hook, signing), the generated profile is removed again, so the same command can be run once git is fixed.
- If creating or pushing fails after the commit, the profile and its commit stay where they are, the one command to retry is printed, and it exits 78. When only the push over ssh failed, it prints the https way too. A signal (Ctrl-C, `kill`) stops `gh` or git, prints how to finish by hand and exits 130.
- `-n` says where it would push and what depends on what is there. It does not look at the repository, and asks `gh` who you are only when git's configuration does not say.
- DIRECTORY and `--profile` name the same thing; passing both exits 64. Here and in every other command, an address in their place (anything with `://`, or with a password before an `@`) exits 64 too, and is not printed.

### Configuring it

```bash
dota configure                        # at a terminal: ask which configurations to start from
dota configure --flow ruby            # start from that one; see the table below
dota configure --flow ruby,python     # both of them, merged into one configuration
dota configure --flow manual          # pick from what the complete configuration has, then the agents you use
dota configure -y                     # take the complete configuration as it is, then open it in your editor
dota configure --flow curated         # every block kept as shipped; asks only for your agents
dota configure --flow minimal         # every block dropped; add what you want later
dota configure --answers answers.yml  # answers from a file, or a whole configuration to use as it is
dota configure -n                     # ask and check, then print the configuration; write nothing
dota configure --no-context           # leave your context files for later
dota configure --edit --with vscode   # skip the questions: edit the configuration, then validate it
```

`configure` writes the profile's `config/configuration.yml` from the configurations the gem ships. At a terminal it first asks which: move with the arrow keys, mark one or more with the space bar, and press Enter. `--flow` answers that question, with commas between several:

| `--flow`      | In the menu     | What it installs                                                                                  |
| :------------ | :-------------- | :------------------------------------------------------------------------------------------------ |
| `ruby`        | Ruby            | The gem's Ruby skills, and one for Active Record                                                  |
| `python`      | Python          | `uv`, the gem's Python skill, and skills for uv, ruff, ty (Astral) and Pydantic                   |
| `javascript`  | JS/TS           | Skills for React and interface review (Vercel), and browser tests (Anthropic)                     |
| `rust`        | Rust            | `rustup`, and skills for idiomatic Rust and for avoiding unsafe code (Google)                     |
| `go`          | Go              | Skills for current Go, concurrency, and debugging with pprof                                      |
| `cpp`         | C++             | Skills for C++20 to 26 (Trail of Bits) and the C++ Core Guidelines                                |
| `claude-code` | Claude Code     | Claude Code, `agent-lock`, and skills for sub-agents, reviews, and writing skills and MCP servers |
| `codex`       | Codex           | Codex CLI, and skills for pull requests, Markdown and OpenAI's Agents SDK                         |
| `gemini-neon` | Gemini Neon     | Google's Antigravity CLI (`agy`), and a skill for the Gemini API                                  |
| `minimal`     | Minimal         | Nothing but the instructions and your context                                                     |
| `curated`     | Complete        | Everything in [`configuration.example.yml`](resources/configuration.example.yml)                  |
| `manual`      | Select manually | What you pick from the complete one                                                               |

The first nine are the files in [`resources/configurations`](resources/configurations), and each also installs the skills you keep in the profile's `src/skills`. Ruby, Python, JS/TS, Rust, Go, C++ and Complete name no coding agent, so at a terminal `configure` asks which ones you use; without one, or with `--flow NAME -y`, it keeps the ones you chose last time and says so. `-y` alone takes Complete exactly as it ships. No configuration needs a credential to install.

The first nine go together in any combination. When one of them names a coding agent, the result has the agents they name, and `configure` does not ask for others. `configure` merges them: what several of them have is in the result once, and a source then installs the skills that any of them asked for. The merged configuration is validated like any other before it is written. `minimal`, `curated` and `manual` are each about the whole configuration, so each stands alone.

A configuration cannot choose an agent's model. `agy` starts on Gemini Neon when your plan includes it (Free and Plus do not); `/model` inside `agy` changes it. `agy` reads the skills in `~/.agents/skills`, and your instructions through `~/.gemini/AGENTS.md`, which `install` links. It cuts off a rule file after 24,000 bytes.

A manual selection asks about the complete configuration in up to five lists, with what you had before marked. The first time everything is marked, except in the second and the last list:

1. the sources,
1. which of those should install everything they offer, without the filters the gem ships (only for sources with `include_*` or `exclude_*` filters),
1. the skills of the gem's own `bundled` source, when you kept it,
1. the command-line tools,
1. the coding agents you use (Claude Code, Codex, Amp, opencode, Antigravity), which fills `agents:` with each one's `exists` line and the vendor's own `installer` line.

The last question offers your editor, to add more sections.

- The configuration is validated against the schema and by the installer's own checks before it is written. A different configuration already there is copied first to `configuration.yml.backup.on.<YYYY-MM-DD>`, which the profile's `.gitignore` keeps out of git; an identical one is left alone. If it holds sections no shipped configuration has (ones you added by hand), `configure` names them before writing: they stay only in that backup, so copy them back with `dota configure --edit`.
- Your answers are saved in the profile as `.dota.customizations.yml`, in the `--answers` format below. The next `dota configure` asks again, with them as the defaults; `--flow manual -y` takes them without asking. `-y` alone answers nothing, so it leaves them as they are.
- It rewrites one section of the profile's `config/AGENTS.md`, "Tools this profile installs", to match the executables you kept. The rest of the file stays as you wrote it.
- `--edit` opens the existing configuration in an editor (`--with vscode`, `cursor`, `vim`, `emacs` or `jetbrains`; otherwise `$VISUAL`, then `$EDITOR`) and validates it when the editor closes. For an editor that opens its own window (VS Code and its relatives, Zed, Sublime Text, TextMate, BBEdit, JetBrains, gvim), dota adds the flag that makes it wait when `$VISUAL` or `$EDITOR` lacks it. An invalid file stays as you left it.
- With nobody at a terminal and none of `-y`, `--answers`, or a `--flow` other than `manual`, it exits 64. It commits only the context files you wrote in; `install` offers to commit the rest.

At a terminal, `configure` ends by offering to open your context files in the editor, one by one: `context/about-me.md`, `context/how-i-like-to-work.md` and `context/forbidden-identities.md`, which `install` gives to every agent.

- A file you already have is opened as it is, never replaced. A missing one starts from the gem's template.
- The files you wrote in go into one commit, `Write my agent context`. Nothing else in the profile does, staged or not.
- A template you left as it was, or emptied, is not committed; one that `configure` had just copied is removed again.
- Answer no, or pass `--no-context`, to skip this. `--context` and `-y` open the files without asking. Without a terminal the step is skipped, and `configure` says so.
- If your editor returns at once anyway, the files stay where they are for it to open, and `configure` prints the command that commits them later.
- If the editor cannot be found or fails, your configuration and the files you saved stay, and `configure` tells you.

An answers file names a choice (`keep`, `unfilter` or `drop`; `true` and `false` mean keep and drop) for any block, and the agents. Whatever it leaves out is asked, or taken from the flow. `flow` may be a list, such as `flow: [ruby, python]`. With the first nine configurations it may name only the agents:

```yaml
flow: manual
sources:
  google-cloud-data: unfilter
  private-plugins: drop
skills:
  postgres-analytics: drop
executables:
  openlanes: keep
agents: [claude, codex]
```

On another machine, run `clone` instead of `generate`:

```bash
dota local clone git@github.com:you/my-agent-profile             # into the default profile directory
dota local clone ~/backups/my-agent-profile.git --profile ~/me   # any address git clone accepts, anywhere
dota local clone git@github.com:you/my-agent-profile -n          # say what it would do; no network, nothing written
```

`clone` uses your own git credentials (an SSH key, `gh auth setup-git`, or a git credential helper); `dota` never asks for, reads or stores one. A URL with a password or token in it (`https://TOKEN@host/...`) is refused with exit status 64 before git runs, also when the URL is mistyped (`https:/TOKEN@host/...`), so a secret cannot end up in `.git/config` or the keychain; everything dota prints itself, the error for a wrong command line included, masks the userinfo of a URL as well. Two forms cannot be told from a URL without a secret, and are neither refused nor masked: a token with a `/` in it and no user name (`https://to/ken@host`), and a password that starts with digits and a `/` (`https://me:12/secret@host`), which reads as a port. What an installer prints is its own. An address with whitespace in it is refused too; a path with spaces starts with `/`, `./`, `../` or `~/`. It never writes over anything: it refuses a destination that holds files, and points at `git -C DIR pull` when that is already a checkout. It clones into a hidden, private scratch directory beside the destination and renames it into place, private to you (mode 0700), only when the clone has a `.dot-agent.yml` and a `config/configuration.yml`, both regular files in real folders rather than links. Anything else exits with status 78, naming what is wrong, and removes the scratch directory and any parent directory it created. A signal that reaches `dota` alone (`kill`, a closed terminal) stops git, which is waited for, and exits with status 130. It runs no installer and changes nothing in the repository.

### Keeping it in step

```bash
dota local commit                  # check the configuration, then commit every change in the profile
dota local commit -m "Add a skill" # with your own message
dota local push                    # push the commits to origin
dota local pull                    # on another machine: bring the profile up to date, then run dota install
```

- `commit` runs the `config validate` checks before it touches git, and refuses until they pass. It also refuses while a merge conflict is unresolved, and when a directory in the profile is a git repository of its own (a skill you cloned into `src/skills/`), because git would commit an empty link instead of its files. The message is `Update my dot-agent profile` unless `-m` gives another. git needs a `user.name` and `user.email`.
- `push` sends commits only, and says so when there are changes you have not committed. It refuses to send again the commits `origin` dropped, as after a reset and a force-push on another machine.
- `pull` fast-forwards, and never rebases, whatever your git configuration says. It stops when the profile has changes of yours that are not committed, untracked files included, when `origin` adds a file that is ignored here (such as `.env`), when both sides have commits and yours change a file of yours, or when `origin` dropped commits you still have; then it prints the command to run.
- The files `dota` itself writes there do not stop a `pull`: `config/file-manifest.csv`, `config/source-commits.csv`, and their rules in `.gitattributes`. When only they changed here, `pull` keeps what both sides added. When you committed them and `origin` has new commits too, it merges the two and says so; `dota local push` shares the merge. It stops when one of them holds a line of your own, is a link or executable, or has a line staged that is in neither the file nor your last commit, and says which.
- `commit` and `push` name each file and line that looks like a secret, never the value, and go on; `push` also reads the older versions in commits `origin` does not have. When `install` or `gather` finds one, it does not offer to commit or push, and `-y` does not change that: take the secret out, or run these two yourself.
- Each works on the profile's own repository only: it refuses when git would use another one, and ignores `GIT_DIR` and the like.
- Each takes `-n`, which reaches no network and changes nothing. A refusal, or a git failure, exits 78 and names the command to run.

### Bringing the skills you already have

```bash
dota local gather -n                                   # list what would be copied, and to where; change nothing
dota local gather                                      # copy it into the profile and add it to the configuration
dota local gather --except ~/.codex/skills,~/.grok     # leave out what is in these directories
dota local gather --skills pdf,tidy                    # only these skills, and no plugins
```

- It looks in the folders where Claude Code, Codex, Amp, opencode, Grok, Pi and Antigravity keep skills and plugins you added, and in `~/.agents`. It passes over what `dota` installed, what the agents keep for themselves, and marketplace plugins. The originals stay where they are. After the next `install`, one in `~/.agents` follows your profile like any installed skill, but `dota` knows it did not write it: it is saved under `~/.agents/.backups` before anything replaces or removes it.
- Copies go to `src/vendor/skills/<vendor>/<name>` and `src/vendor/plugins/<vendor>/<name>` in the profile, as real files without `.git`. The vendor is read from the skill's git remote, lock file or manifest; when none says, it is the folder it was in, such as `claude`. Nothing already in the profile is replaced.
- When two skills have one name, the newer version is taken and you are told why. When they are different skills, or it cannot tell, it asks which to keep: `a` answers for this one, `A` also for every later one from the same directory. Without a terminal it copies neither and exits 1.
- It adds the sources to `config/configuration.yml`, keeping your comments, after saving the old file beside it. Then it offers to commit what it added. When a file in that commit looks like it holds a secret, it names the file and line and makes no offer, on this run and every later one: take the secret out, or run `dota local commit` when it is none.
- It tells you when `install` would leave a gathered skill out, because you narrowed its source, or would take it instead of another source's skill of the same name. What it cannot read it names, goes on, and exits 1.

### Starting clean

`purge` deletes your own skills, so take these steps in this order:

```bash
dota local purge -n                                # 1. list what would go; change nothing
dota local purge --reset-my-environment --backup   # 2. move it to a backup, and say how to put it back
dota local purge --reset-my-environment            # 3. or delete it for good, with no backup
```

> [!CAUTION]
> Without `--backup` the skills and plugins you confirm are gone for good. `--backup` does not keep marketplace plugins either: it keeps only the commands to install them again, so what you changed inside one is lost.

- It removes the skills and plugins `dota` did **not** install, for the agents your configuration names and in `~/.agents`. A skill that was there first counts as yours, also when it is the same as one your profile installs. `--reset-my-environment` is the only thing that makes `dota` remove or move what it did not install; without it, or without a terminal, it changes nothing and exits 64.
- `dota local gather` keeps what you want in your profile, but it is no full copy. It leaves out marketplace plugins, plugins written for one agent only (Amp, opencode and Pi), Antigravity's plugins, the older of two versions of a skill, the `.git` history of a skill that is a repository, folders that are no skill or plugin, and what it cannot read. Files your profile's `.gitignore` covers are copied but never committed. Use `--backup` as well.
- `-n` removes nothing and needs no flag. It asks each agent for its list of plugins (`claude plugin list`, and so on; at most 30 seconds each), and the agents may write files of their own while they answer, such as a log or a cache.
- It lists everything for one agent, asks, and goes on to the next. The default is No and there is no `-y`. Nothing is removed until every question is answered.
- `--backup` copies everything to `~/.local/share/dot-agent/purge-backup/<time>/` and compares the copy before it deletes anything; when that fails, nothing is deleted. To put everything back, run `sh RESTORE.txt` in that folder. It writes over nothing: when `dota install` has put a skill of the same name there since, it names it, and you move that away first.
- Marketplace plugins are removed by the agent's own command (`claude plugin uninstall`, `codex plugin remove`, `grok plugin uninstall`, `pi remove`), and a backup holds the commands to install them again. The data they saved is kept where the agent can keep it (Claude Code and Grok). Packages Amp and opencode installed themselves are left to you.
- A link is removed as a link. Folders that are not recognisably a skill or a plugin, links that lead nowhere, and anything reached through a linked folder stay, and are named. What the agents keep for themselves, hidden files and loose files stay too, without a word. An agent's marketplace plugins stay, and are named, when its folder or its settings file is a link: removing them would write there.

### Leaving

```bash
dota local remove -n   # list what would be removed; change nothing
dota local remove      # list it, ask, then remove it
dota local remove -y   # without asking
```

- It removes the files `dota` copied into `~/.agents` and the links it made, then the local profile. A file you edited or added is kept and reported, and so is a file of yours that a link took the place of: it says where the dated backup is, beside the removed link. A skill that was there before `dota` and is the same as your profile's is moved to `~/.agents/.backups`, since `dota` did not write it.
- It takes the hooks `dota hooks` added out of each agent's file first, after a dated backup; the file is rewritten as JSON indented by two spaces, with everything else in it kept. A hook that stays and runs something in the profile is named with its file, for you to delete. Not looked at are `settings.local.json`, a project's own settings, and plugins `dota` did not generate (it writes `dota-hooks.ts`).
- It needs git 2.29 or newer.
- It refuses, with exit status 78, unless your remote can give back everything in the profile. It contacts `origin` for the commits, and compares every file with a fresh checkout, so a file git ignores, a token a git filter redacts, a git hook or a git-lfs file stops it too. `-n` does not use the network. Old configurations `dota configure` moved aside are the exception: the list names them, and they go with the profile.
- It never touches the repository on GitHub, the coding agents, the executables, or the backups in `~/.agents/.backups`. It leaves the fetched sources in `~/.local/share/dot-agent` and says so.

A profile holds:

| Path                               | What it is                                                                              |
| :--------------------------------- | :-------------------------------------------------------------------------------------- |
| `.dot-agent.yml`                   | The marker that says the directory is a profile                                         |
| `config/configuration.yml`         | What `install` installs; [CONFIGURATION.md](CONFIGURATION.md) documents every key       |
| `config/configuration.schema.json` | The gem's schema, for your editor; git-ignored, and refreshed by every `install`        |
| `config/file-manifest.csv`         | Every file `install` installed, for every machine; written by `dota`, see below         |
| `config/source-commits.csv`        | The commit of each repository `install` uses, moved by `refresh`; written by `dota`     |
| `config/AGENTS.md`                 | Your own instructions, appended to the gem's generic ones                               |
| `context/`                         | Files every agent may read, installed at `~/.agents/context`                            |
| `src/skills`, `src/plugins`        | Skills and plugin bundles you write yourself, installed with `local:` sources           |
| `src/hooks`                        | The scripts your `hooks:` run, from where they are                                      |
| `src/vendor/`                      | Skills and plugins `dota local gather` copied from your agents' folders                 |
| `README.md`, `.gitignore`          | A short guide to the profile, and the ignore rules that keep keys and `.env*` out of it |

Machines stay in step by pulling the profile (`dota local pull`) and running `install`, which brings what is not there yet and what changed in the profile itself. After a `dota refresh` on another machine, run `dota install --overwrite` instead: it brings the installed skills to the commits that machine recorded. Do not run `dota refresh` to catch up, since that moves the recorded commits for every machine. `dota` keeps no other shared state. `install` warns when `config/configuration.yml` has uncommitted changes, and installs the working copy. After a successful run that left the profile with changes, or with commits `origin` does not have, it lists the changed files and offers to commit them (`Update my dot-agent profile`) and push; `-y` accepts, and `-n` or a run with nobody at a terminal prints the two commands instead.

### Agents and executables

```bash
dota agents                     # which agents are here, and how to install the rest
dota agents install claude      # install one that is missing
dota agents install --reinstall # run the installers even for agents already here
dota agents update              # run every agent's update: line
dota executables update bt -n   # what bt's update: line would run
```

The list goes to STDOUT, so it can be piped; `install` and `update` report on STDERR. `--reinstall` goes with `install` only, and `-n` with `install` and `update`: anywhere else they exit 64. An entry you name that has no line to run (`installer:`, or `update:`) exits 78 before any other runs; without names, such an entry is reported and skipped.

### Hooks

```bash
dota hooks                 # put the configuration's hooks: into every agent it lists
dota hooks claude -n       # what would change in Claude Code's settings
dota hooks --typescript    # also generate the plugins that run them in Amp, opencode and Pi
```

A hook is a program an agent runs at a fixed point of a session, such as before each shell command. Declare it once, in the format Claude Code and Codex share, and keep its script in the profile's `src/hooks/`. `dota hooks` merges it into `~/.claude/settings.json` and `$CODEX_HOME/hooks.json` beside whatever is there, saving a dated backup first, and names every hook an agent cannot run, or would let fail without blocking. A later run takes back only what `dota` added and nobody edited since. Codex runs a new hook only after you trust it through `/hooks`. [CONFIGURATION.md](CONFIGURATION.md#hooks) has the details, including what exit code 2 does in each agent.

### `install` flags

```bash
dota install                  # copy what is not there yet, and what changed in the profile; `dota refresh` updates the rest
dota install --overwrite      # also replace what is there, edited copies saved aside first (see What install does)
dota install --refetch        # fetch every source again, swapping each in only when its fetch succeeds, and rerun the installers of agents and executables already here
dota install --no-sources     # skip assembling; copy what is already assembled
dota install --no-setup       # copy into ~/.agents, but do not link into ~/.claude
dota install --no-executables # run no agent, executable or source installer
```

When an installer or a source fails, `install` carries on with the rest, copies and links it, then names what failed and exits 1. `refresh` does the same for sources. What a failed source installed before stays. Every `✗` line fails the run, with `-n` too, and nothing else does: an installer, clone or command that fails, a filter that takes too long, two skills with one name, a source with no skill or plugin in it. What you left out on purpose is a `·` line and no failure: a source under `--no-executables`, an entry with no `installer:`, a filter that leaves nothing, a `local:` folder that is still empty.

### Choosing what to install

Three flags, and only these three, pick the parts of a run: `--[no-]skills`, `--[no-]plugins` and `--[no-]agents-md`. The other `--no-*` flags of `install` skip a step and combine freely.

| Flags                        | Installs                                       |
| :--------------------------- | :--------------------------------------------- |
| none                         | everything                                     |
| `--x`, one or more           | only those parts, and only the steps they need |
| `--no-x`, one or more        | everything except those parts                  |
| `--x` together with `--no-y` | nothing: a usage error, exit 2                 |

```bash
dota install --agents-md          # only ~/.agents/AGENTS.md and its links: no sources or installers
dota install --skills --plugins   # only skills and plugins
dota install --no-skills          # everything but skills
dota install --agents-md -n       # show every link it would make
```

## Configuration

The configuration is the profile's `config/configuration.yml`, at `${XDG_CONFIG_HOME:-~/.config}/dot-agent/profile` unless `--profile` names another. It has three lists and a mapping:

- `agents:` the coding agents and their install lines.
- `executables:` everything else that should be on `PATH`.
- `sources:` where skills and plugins come from: a repository, a command, a framework, the gem's own skills with `bundled: true`, or the profile's `src/` with `local:`.
- `hooks:` programs the agents run at fixed points of a session, installed by `dota hooks`.

A source is narrowed with `include_skills`, `exclude_skills`, `include_plugins` and `exclude_plugins`: Ruby regular expressions matched against each name, so anchor them with `\A` and `\z` to match a whole name rather than part of one. A source is limited to particular agents with `agents:` or `exclude_agents:`, whose names are matched against the profile's `agents:` block. A source that no configured agent would read is skipped and reported, and what it installed before is removed.

[CONFIGURATION.md](CONFIGURATION.md) documents every key. [`resources/configuration.example.yml`](resources/configuration.example.yml) is what a curated profile starts with, and `resources/configuration.schema.json` validates it in your editor and in `dota config validate`.

## What install does

1. **Installs** every missing entry under `agents:` and `executables:`.
1. **Assembles** every source into `~/.local/share/dot-agent`: clones it into `.sources/<name>` at the commit the profile records (or runs its command there), then builds `skills/` and `plugins/`, applying each source's filters. A `bundled` or `local` source is read in place, from the gem or the profile. A fetch runs in a scratch directory and replaces the previous checkout only once it succeeds.
1. **Copies** that into `~/.agents`, with `AGENTS.md` (the gem's generic text, then the profile's), the profile's context files, and helper scripts in `~/.agents/bin`. Every symlink is resolved, so `~/.agents` holds real files and depends on nothing else. A skill or plugin from a fetched source or from the gem is left as it is once it is there; `dota refresh` updates the ones `dota` copied and nobody edited. What your profile holds itself (`AGENTS.md`, `context/`, and the skills and plugins of `local:` sources) and the scripts are brought up to date by every `install`, unless you edited the installed copy. One that was there first and is the same as its source is saved under `~/.agents/.backups/` before `dota` replaces or removes it. What you edited or made by hand is never replaced; `--overwrite` saves it there too (as `skills/<name>.backup.on.<YYYY-MM-DD>`, say) and installs the source's copy. The exception is an edited `AGENTS.md`, which is saved beside itself as `~/.agents/AGENTS.md.backup.on.<YYYY-MM-DD>`.
1. **Links** every agent's global instructions file to `~/.agents/AGENTS.md` (see [Instructions](#instructions)), and each folder of `~/.agents` (`bin`, `context`, `plugins`, `skills`) into `~/.claude`. A real file where a folder link would go is never replaced; it is reported as a conflict and skipped. A real `skills`, `commands`, `agents` or `plugins` directory in `~/.claude` gets one link per entry instead, and any other real directory is skipped. A link that already points elsewhere is repointed only under `--overwrite`. Instruction files are handled differently: a real one is moved aside first, as the next section describes.

Every file it copies and every link it makes is recorded in `~/.agents/.dot-agent-installed.csv`, on this machine only. That record is how `dota` tells its own copies from yours: a file whose SHA-256 no longer matches, or that has no row, is yours.

### The file manifest

`install` and `refresh` also write `config/file-manifest.csv` in the profile: each file's path, SHA-256 and source, the same list for every machine. Commit it with the profile; `install` offers to. It blocks nothing, since the configuration alone decides what is installed. It tells you two things:

- A skill or plugin that is not in it gets a bold yellow warning, is installed, and is added. That is how something new upstream comes to your notice.
- An installed skill that is not what it lists is named at the end of `install`: this machine differs from the others, or you edited it here. `install` also names those not at the recorded commits (see below), and how many updates of command sources and of the gem's own skills are waiting for `dota refresh`.

Machines may differ, in the version of the gem for one. So each changes only the rows of what it installed or updated in that run. Files the profile's git ignores are not listed.

Two machines may both change it. The profile's `.gitattributes` gives it git's `union` merge, which keeps the lines of both, and the next `install` that reads the source writes one row per file again.

### The recorded commits

`config/source-commits.csv` in the profile holds the commit of each repository your sources come from. Commit it with the profile, and it says for every machine which files to install:

- `dota install` uses the recorded commits, however far upstream has moved. A source without one gets the commit it is at.
- `dota refresh` moves every repository to its newest commit and records it.
- `dota install --overwrite` brings what is already installed to the recorded commits. A plain `install` leaves it as it is, and names the skills and plugins that are not at them.
- `dota list` shows the commit of each source, and what to run when something installed is not at it. It does not ask the network.

So after a `dota refresh` on one machine, commit and push its profile, then run on the others:

```bash
dota local pull
dota install --overwrite      # the same files; edited copies are saved under ~/.agents/.backups first
```

A recorded commit that is gone upstream, after a force push, fails its source with a `✗`; `dota refresh` moves on to the newest one. When two machines refreshed to different commits, the one recorded last counts on both. A source whose `repo:` changes starts again without a record.

Sources that run a command, agents and executables are not covered: `dota` cannot name the version their installers fetch.

Add `~/.agents/bin` to your `PATH`; `install` reminds you when it is missing. It holds:

| Script               | What it does                                                                                                     |
| :------------------- | :--------------------------------------------------------------------------------------------------------------- |
| `create-worktree`    | Cuts a worktree under the checkout's `.worktrees/` from the latest default branch, and prints its path           |
| `create-branch-name` | Turns a few words into a branch name                                                                             |
| `setup-worktree`     | Copies the git-ignored files a new worktree needs (`.env*`, keys)                                                |
| `pr-review-labels`   | Applies review-verdict labels to a GitHub pull request, or `completed` or `merged` to a pull request or an issue |

### The skills about dota itself

Every `dota install`, `--no-skills` included, and every `dota agents install` also installs the skills that teach your agents `dota`. They need no line in the profile. They go into `~/.agents/skills` and are linked into the skills folder of each coding agent on the machine: Claude Code, Codex, Amp, opencode, Grok, Pi and Antigravity.

| Skill                                                   | What it does                                                                                          |
| :------------------------------------------------------ | :---------------------------------------------------------------------------------------------------- |
| `dot-agent`                                             | Teaches an agent `dota`, and how to take a pull request through review with `pr-review-labels`        |
| `/dota-generate [REPO]`                                 | Creates your profile, then its configuration                                                          |
| `/dota-install [agents] [skills] [executables] [hooks]` | Installs those parts, or everything the profile lists except hooks                                    |
| `/dota-refresh`                                         | Moves every source to its newest commit                                                               |
| `/dota-list`                                            | Shows every source and what it installed                                                              |
| `/dota-concept [explain\|show]`                         | Opens the diagrams of how `dota` works in your browser, or explains or draws them in the session      |
| `/dota-sdlc`                                            | Opens the diagram of the review cycle and its labels in your browser                                  |
| `/github-complete <number or URL>`                      | Works out what a pull request or an issue needs next, and does that step: build, review, fix or merge |

- An unedited copy follows the gem. An edited one is left alone; `--overwrite` saves it under `~/.agents/.backups` and replaces it. `dota refresh` does not touch them.
- A skill of the same name in your profile wins: `dota` leaves it alone and says so.
- A skills folder that is a symlink, or is inside one, such as a `~/.config` kept with your dotfiles, gets no links. `dota` says so.
- `dota local remove` takes the skills and their links off again.

In Claude Code you type them as slash commands. There, none of them but `dot-agent` runs unless you ask for it. Other agents may not read that setting, so `/github-complete`, which can merge, says so in its text too.

### The review cycle and its labels

`pr-review-labels` marks where a pull request is on its way from an issue to the merge, so that people and agents pick up where the last one stopped. `dota concept sdlc`, or `/dota-sdlc` in an agent, opens this diagram:

![The software development life cycle: an issue is built into a pull request and labelled completed, which makes it ready for review. A rejection takes completed off until the review is addressed. Approved or passed, it is merged, and labelled merged](docs/images/software-development-life-cycle.png)

```bash
pr-review-labels <pr-url> start                        # review-in-progress
pr-review-labels <pr-url> verdict approved             # or passed, rejected
pr-review-labels <pr-url> opsec ok                     # or issue
pr-review-labels <pr-url> risk low                     # or human
pr-review-labels <pr-url> addressed                    # review-addressed, and completed again
pr-review-labels <pr-url> conflicts resolved           # conflicts-resolved
pr-review-labels <pr-or-issue-url> complete            # completed: ready for review
pr-review-labels <pr-or-issue-url> complete --label shipped "needs docs"
pr-review-labels <pr-or-issue-url> merged              # merged
pr-review-labels <pr-or-issue-url> show                # the labels that are there
```

- `completed` says that the change is built and its pull request is ready for review. `verdict rejected` takes it off, and `addressed` puts it back once the fixes are in. `--label` adds more labels beside it.
- `merged`, in the purple of GitHub, says that the work is on the default branch. It goes on the pull request and on the issues it closes.
- A label the repository lacks is created, in its colour.
- `review-rejected` and `review-opsec-issue` block the merge. Only the reviewer who set one lifts it, with `--clear-blocking`.
- `-n` prints the `gh` commands and changes nothing.

`/github-complete <number or URL>` reads the labels and takes the next step: it builds an issue and labels its pull request `completed`, reviews a pull request nobody has reviewed, fixes a rejected one, and merges one that is approved or passed, cleared for security, and low risk, then labels it `merged`. One run does one step. A number is a pull request or an issue of the repository you are in; without an argument it prints its help and opens the diagram above in your browser. It never merges over changes a person asked for, or commits nobody reviewed, and asks first when a label says that a person should merge.

### Instructions

`~/.agents/AGENTS.md` is the gem's generic `AGENTS.md` followed by the profile's `config/AGENTS.md`. A profile section whose heading matches a generic one replaces it, and `install` says which. Every agent reads the file through a relative symlink:

| Link                                  | Read by                                                                               |
| :------------------------------------ | :------------------------------------------------------------------------------------ |
| `~/AGENTS.md`                         | the agents.md convention                                                              |
| `~/.claude/CLAUDE.md`                 | Claude Code                                                                           |
| `$CODEX_HOME/AGENTS.md` (`~/.codex`)  | Codex                                                                                 |
| `~/.config/AGENTS.md`                 | Amp, which ignores `XDG_CONFIG_HOME`                                                  |
| `$XDG_CONFIG_HOME/opencode/AGENTS.md` | opencode                                                                              |
| `~/.gemini/AGENTS.md`                 | Antigravity CLI (`agy`), see [its rules](https://antigravity.google/docs/rules/)      |
| `$XDG_CONFIG_HOME/agents/AGENTS.md`   | the path proposed in [agents.md #91](https://github.com/agentsmd/agents.md/issues/91) |

Missing parent directories are created. A real file where a link goes is moved aside first, as `<name>.backup.on.<YYYY-MM-DD>`; earlier backups are never touched.

## What the gem ships

| Path                                  | What it is                                                                    |
| :------------------------------------ | :---------------------------------------------------------------------------- |
| `resources/config/AGENTS.md`          | Generic instructions for every agent, the first half of `~/.agents/AGENTS.md` |
| `resources/profile/`                  | The template `generate` copies into a new profile                             |
| `resources/skills/`                   | Skills written for this setup, installed by a `bundled: true` source          |
| `resources/hooks/`                    | The TypeScript `dota hooks --typescript` assembles a plugin from              |
| `resources/bin/`                      | The helper scripts copied into `~/.agents/bin`                                |
| `exe/pr-review-labels`                | The review-label script, installed on `PATH` and copied into `~/.agents/bin`  |
| `resources/configuration.example.yml` | The example configuration, with its schema beside it                          |

The gem is public and ships nothing personal: no one's instructions, context, private paths or email addresses. Personal material lives in a profile.

## Developing

```bash
git clone https://github.com/kigster/dot-agent && cd dot-agent
bundle install
bundle exec rspec        # the suite, in-process
bundle exec rubocop      # lint
bundle exec exe/dota -h  # the CLI from the checkout
```

Point `HOME`, `XDG_CONFIG_HOME`, `CODEX_HOME`, `DOT_AGENT_ROOT`, `AGENTS_DIR` and `CLAUDE_DIR` at scratch directories to try it without touching your own. [AGENTS.md](AGENTS.md) describes the architecture and conventions.

To release, install the changelog generator once (`gem install github_changelog_generator`). Then, with the new version merged:

```bash
git switch main && git pull
rake release             # changelog, build, tag, push, GitHub release, gem push; RubyGems asks for your MFA code
```

If it fails before the gem is published, run it again.

______________________________________________________________________

© 2026 Konstantin Gredeskoul, MIT License

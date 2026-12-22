# Configuring dot-agent

One YAML file in your personal profile decides what `dota install` puts on this machine: which coding agents, which other executables, and which skills and plugins, from where. Its `hooks:` section is what `dota hooks` installs. This document covers every key.

> [!WARNING]
> `install` runs the commands this file names: vendor installers (often `curl … | sh`), `npx`, `git clone`. Read every line before you run it, and back up `~/.claude` and `~/.agents` if you are unsure. `install` itself never deletes anything `dota` did not copy without saving it first, but the installers you list may.

## Where the file lives

The configuration is `config/configuration.yml` inside the profile, a private git repository at `${XDG_CONFIG_HOME:-~/.config}/dot-agent/profile`. Every command takes `--profile DIR` to read another. The profile root may be a symbolic link; the files dot-agent reads inside it may not.

A directory is a profile only when its `.dot-agent.yml` says so:

```yaml
schema_version: 1
type: personal-profile
```

Without a profile, `install` stops before it installs, copies or links anything, and names `dota local generate`; without a configuration, it names `dota configure`.

```bash
dota local generate                  # create a profile and publish it as a private repository
dota configure                       # write its configuration from one the gem ships, or block by block; see the README
dota configure --edit --with vscode  # open the profile's configuration in an editor, then validate it
dota config validate                 # check the profile's configuration with both validators
dota config validate other.yml       # check any other file
dota examples                        # print the complete example
```

The complete example is [`resources/configuration.example.yml`](resources/configuration.example.yml), smaller ones for one language or one agent are in [`resources/configurations`](resources/configurations), and the schema is [`resources/configuration.schema.json`](resources/configuration.schema.json) (JSON Schema 2020-12). Editors with the YAML language server read the schema and complete keys as you type.

Validation happens twice, and the two agree: the JSON schema, and the same rules in Ruby, with messages that name the key and suggest the one you probably meant. `config validate`, `configure` and `local commit` run both; `install` runs the Ruby checks.

## What install does with it

```mermaid
flowchart LR
  C[configuration] --> A[agents: installers]
  A --> E[executables: installers]
  E --> S[sources]
  S --> SRC["~/.local/share/dot-agent/.sources/&lt;name&gt;"]
  SRC --> SK[skills/]
  SRC --> PL[plugins/]
  SK --> AG["~/.agents"]
  PL --> AG
  AG --> CL["~/.claude (links)"]
  AG --> IN["~/.agents/AGENTS.md: linked from every agent's instructions file"]
```

1. Installs every missing entry under `agents:`, then under `executables:`. Binaries come first because a source may need one: `bt setup skills` cannot run without `bt`.
1. Clones or updates every source into `~/.local/share/dot-agent/.sources/<name>`, or runs its command there, and builds `skills/` and `plugins/` beside it. A `bundled` or `local` source is read in place.
1. Copies the result into `~/.agents` as real files, with `AGENTS.md` (the gem's generic text, then the profile's `config/AGENTS.md`) at `~/.agents/AGENTS.md` and the profile's `context/` at `~/.agents/context`, then links `~/.agents` into `~/.claude` and every agent's instructions file (`~/AGENTS.md`, `~/.claude/CLAUDE.md`, Codex, Amp, opencode, Antigravity) to that `AGENTS.md`.

`dota install --no-executables` skips step 1 and every source command. `--skills`, `--plugins` and `--agents-md` narrow a run to those parts, and `--no-skills` and the like leave a part out; `install --agents-md` alone fetches no source and runs no installer, but still needs a valid profile. The README's "Choosing what to install" has the table. `dota refresh` moves every source to its newest commit, updates the installed skills and plugins nobody edited, and relinks, without running any installer; `install` leaves the ones that are there as they are, except those of a `local:` source, which follow the profile. `dota install --refetch` fetches every source again, at its recorded commit, each into a scratch directory that replaces the old checkout only when the fetch succeeds, which is the answer to "these skills went stale and I cannot tell where they came from."

## Top-level keys

```yaml
agents: [...]       # the coding agents
executables: [...]  # everything else that should be on PATH
sources: [...]      # where skills and plugins come from
hooks: {...}        # programs the agents run at fixed points of a session
```

Any other key is an error, and so is an empty file. A block is a list (`hooks:` is a mapping): for none, leave it out or write `agents: []`. A key with nothing after it is an error everywhere.

`dota config validate` and every command that reads the file refuse the same configurations, with exit code 78, before anything is changed.

## `agents:` and `executables:`

Both blocks take the same entries:

```yaml
agents:
  - name: claude
    installer: curl -fsSL https://claude.ai/install.sh | bash
    exists: command -V claude >/dev/null
    update: claude update

executables:
  - name: no-mistakes
    installer: curl -fsSL https://raw.githubusercontent.com/kunchenguid/no-mistakes/main/docs/install.sh | sh
    exists: command -V no-mistakes >/dev/null
```

| Key         | Required | Meaning                                                                                                                                                                                            |
| :---------- | :------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `name`      | yes      | What it is called: one word without white space or `/`, once per block. Sources name agents in `agents:` / `exclude_agents:` by this.                                                              |
| `installer` | no       | The vendor's own install line, copied from their install page. It runs through a shell, because a `curl … \| sh` needs one. Without it, dota only looks whether the entry is here.                 |
| `exists`    | no       | How to tell it is already installed. Any command line, through a shell; exit 0 means installed and the installer is skipped. Without it, the check is whether something named `name` is on `PATH`. |
| `update`    | no       | How to bring it up to date. Only `dota agents update` (or `executables update`) runs it.                                                                                                           |

Write `exists:` for a binary named differently from its entry, one that lives outside `PATH`, or one where being on `PATH` is not the same as being set up.

The `agents:` list is also what a source's `agents:` and `exclude_agents:` are matched against.

## `sources:`

Every source has a `name` and a `type`. A name is letters, digits, `.`, `_` and `-`, starts with a letter, digit or `_`, and is unique ignoring case; `manifest.json` and `copying.json` are taken. `path:` and `local:` are relative paths with no `.` or `..` parts and no backslashes.

| Type        | What it installs                                                                                                                           |
| :---------- | :----------------------------------------------------------------------------------------------------------------------------------------- |
| `skills`    | Clones `repo`. Every `SKILL.md`-rooted directory under `path` (the repository root by default), at any depth, becomes `skills/<dir-name>`. |
| `plugin`    | Clones `repo`. The directory at `path` becomes one bundle, `plugins/<name>`. Its own `skills/` children are also installed as skills.      |
| `plugins`   | Clones `repo`. Every directory under `path` becomes its own bundle, which is the shape of a marketplace repository.                        |
| `command`   | No repository. Runs `install:`, then installs the skills and bundles it wrote.                                                             |
| `framework` | No repository. Runs `install:`, and adopts nothing: the framework puts its files wherever it likes.                                        |

### The gem's skills: `bundled: true`

```yaml
- name: bundled
  type: skills
  bundled: true
  exclude_skills: /\Apython-conventions\z/
```

The skills that ship inside the gem, read from where the gem is installed. Leave the source out to install none of them. It takes the filters and agent keys, and nothing else: no `repo`, `path`, `install` or `adopt`.

### The profile's own: `local:`

```yaml
- name: private-skills
  type: skills
  local: src/skills
- name: private-plugins
  type: plugins
  local: src/plugins
```

Skills and plugin bundles you keep in the profile itself. The path must be under `src/`; anything else is refused. `type` is `skills`, `plugin` or `plugins`, and the directory is read in place, so an edit there reaches the next `install` without a commit. A local skill with the same name as one from another source wins, and `install` says so. A link inside the directory that leads out of it is refused.

`dota local gather` adds sources of this kind for what it copies: `vendor-skills` (`local: src/vendor/skills`) for all the skills, and one `vendor-plugins-<vendor>` for each vendor's plugins. They are ordinary sources; rename or narrow them as you like.

### Repository sources: `skills`, `plugin`, `plugins`

```yaml
- name: ruby-marketplace
  type: skills
  repo: https://github.com/hoblin/claude-ruby-marketplace
  path: plugins
  include_skills: /\A(rspec|activerecord)\z/
```

- `repo` is any URL `git clone` accepts, HTTPS or SSH.
- `path` is the directory inside the repository to install from.
- The clone stays in `.sources/<name>`. `dota install` keeps it at the commit in the profile's `config/source-commits.csv`, and `dota refresh` moves it to the newest one of the default branch and records that. `dota list` shows it. Command sources have no recorded commit.
- What is installed already moves with `dota refresh`, or to the recorded commit with `dota install --overwrite`.
- Another `repo` drops the recorded commit and clones again.

### Command sources

```yaml
- name: quota-axi
  type: command
  install: npx skills add kunchenguid/quota-axi --skill quota-axi --yes
  adopt: [skills, plugins]   # the default; name one to take only that half
```

- **No shell.** The line is split into words and run directly, so a stray quote or `$HOME` means nothing, and pipes and redirects do not work. Put those in a script and call the script.
- **It runs inside `.sources/<name>`,** which is first made a git repository of its own, so an installer with a `--local` flag configures that directory rather than walking up into something else.
- **It runs once.** A command whose directory already exists is left alone, because `npx` re-downloads on every run. `install --refetch` runs it again.
- **Only a run that succeeds counts.** The command runs in a scratch directory, which becomes `.sources/<name>` only when it exits 0. A command that fails halfway leaves nothing behind and runs again next time.
- **What it wrote is installed like a clone.** Skills and bundles under `.claude/` or `.agents/` in that directory go into `skills/` and `plugins/`. `path` narrows that to one directory, and `adopt:` takes only skills or only plugins.

> [!WARNING]
> Never pass a global flag. `npx skills add … -g` writes into `~/.claude/skills`, where nothing records where it came from, no filter narrows it, and tightening a filter never takes it back. Without `-g` the same command writes `.claude/skills/<name>` inside `.sources/<name>`, an ordinary source tree that everything in this document applies to.

### Framework sources

```yaml
- name: firstmate
  type: framework
  install: git clone --depth 1 https://github.com/kunchenguid/firstmate firstmate
```

A framework is a command that installs more than skills or plugins: a whole agent distribution, a set of hooks, files across `~/.agents`. It runs the way a command source does (no shell, inside `.sources/<name>`, once until `--refetch`), but dot-agent adopts nothing from it and so prunes nothing either. `repo`, `path`, `adopt` and the filters are refused on a framework. dot-agent gives the fewest guarantees about this type: what the command does is between you and its author.

[firstmate](https://github.com/kunchenguid/firstmate) has no installer: the clone is the distribution, and you start your agent from inside it (`~/.local/share/dot-agent/.sources/firstmate/firstmate`). It ships projects through [no-mistakes](https://github.com/kunchenguid/no-mistakes); list that under `executables:` to have it installed.

## Narrowing a source

| Key               | Effect                                                                    |
| :---------------- | :------------------------------------------------------------------------ |
| `include_skills`  | Install only the skills whose name matches.                               |
| `exclude_skills`  | Install every skill except those whose name matches.                      |
| `include_plugins` | Install only the bundles whose name matches.                              |
| `exclude_plugins` | Install every bundle except those whose name matches.                     |
| `adopt`           | A list: `[skills]`, `[plugins]` or both (`command`, `plugin`, `plugins`). |

- **Values are regular expressions.** The slashes are optional; `/re/i` and the `m` and `x` flags work. Anchor whole names with `\A` and `\z`, because a bare `tdd` also matches `tdd-helper`.
- **Matched against the installed name**, the `skills/<name>` or `plugins/<name>` you would look for, not the path inside the source.
- **Both keys of a pair may be set, and order decides.** Rules apply top to bottom, the last match wins, and a name nothing matches gets the opposite of the first rule. `include_plugins: /.*/` followed by `exclude_plugins: /\Aruby-lsp\z/` takes every bundle but that one.
- **Neither pair reaches inside a bundle.** The skills pair decides which skills fan out into `skills/`; the plugins pair decides which bundles are copied. A bundle stays whole.
- **Tightening a filter or removing a source takes things back.** The next run removes what it installed last time and no longer installs, from the work directory and from `~/.agents`, and the link step sweeps the dangling links out of `~/.claude/skills`. A removed source's checkout under `.sources` goes too. A copy in `~/.agents` edited after dot-agent made it, and anything dot-agent did not make, is left alone and reported. Nothing the configuration still asks for is taken back, also when the run had to leave it as it was: a plugin you edited keeps its skills, as far as the filters admit them.

## Saying which agents a source is for

| Key              | Effect                                               |
| :--------------- | :--------------------------------------------------- |
| `agents`         | Only for these agents.                               |
| `exclude_agents` | For every agent in the `agents:` block except these. |

- **One or the other**, never both on one source. Each is a list of names as the `agents:` block writes them, none of them twice.
- **Leaving both out means portable.** Most sources are, so the vendor-locked source is the one that has to say so.
- **Names are matched against the `agents:` block.** A source no configured agent would read is skipped and reported, and what it installed before is removed, because being for nobody here is a decision.
- **A source that could not be fetched keeps what it installed.** A network that was down is not an instruction to uninstall anything. The run installs everything else, then exits 1 and names the source.
- **A filter gets one second per name, and all filters of a source five seconds.** A source that needs longer fails, instead of hanging the run.
- **A symlink inside a plugin is installed as what it leads to**, and `.git` is left out. A link that leads out of the source fails it.

## `hooks:`

A hook is a program a coding agent runs at a fixed point of a session: before a tool call, after an edit, when it is about to stop. Declare them once here, and `dota hooks` puts them into each agent the `agents:` block lists.

```yaml
hooks:
  PreToolUse:
    - matcher: Bash
      hooks:
        - type: command
          script: src/hooks/guard.sh   # a file in this profile
          timeout: 10
  Stop:
    - hooks:
        - type: command
          command: say done
```

The format is the one [Claude Code](https://code.claude.com/docs/en/hooks) and [Codex](https://learn.chatgpt.com/docs/hooks.md) share: an event, a list of matcher groups, and the handlers of each group. Every event of either agent is accepted, and every documented setting of a handler. One key is dota's own:

| Key      | Meaning                                                                                                                                                                                                          |
| :------- | :--------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `script` | Instead of `command`: an executable file under the profile's `src/hooks/`. Each agent gets its absolute path in the profile, with `args` quoted after it, so an edit to the script needs no second `dota hooks`. |

- Make a script executable (`chmod +x`) and start it with `#!`. A script that is missing, a link, or not executable stops `dota hooks` before it writes anything.
- A `matcher` is a list of exact names separated by `|`, or a JavaScript regular expression. One that is neither, such as `Bash(`, is an error.
- A `timeout` is in seconds, from 1 to 86400, a day.
- An unknown event or key is an error, and so is `if:` on an event that is not a tool call: Claude Code would never run that hook, and say nothing.
- `command` is passed on as it is, so write absolute paths in it. A project's own scripts belong in that project's settings.

### Installing them

```bash
dota hooks                 # every configured agent
dota hooks claude codex    # only these
dota hooks --typescript    # Amp, opencode and Pi as well
dota hooks -n              # say what would change, write nothing
```

| Agent                   | Where the hooks go                                                                                                                                 |
| :---------------------- | :------------------------------------------------------------------------------------------------------------------------------------------------- |
| `claude`                | `~/.claude/settings.json`                                                                                                                          |
| `codex`                 | `$CODEX_HOME/hooks.json`. Codex runs a new or changed hook only after you trust it: open `/hooks` in Codex. dota never writes that trust.          |
| `grok`                  | Nowhere when Claude Code gets them too, since Grok reads `~/.claude/settings.json` by itself. Otherwise `$GROK_HOME/hooks/dota.json`               |
| `amp`, `opencode`, `pi` | They run plugins rather than hooks. With `--typescript` each gets one generated file, `dota-hooks.ts`; without it, dota names the flag and goes on |

dota names any other agent in the `agents:` block and gives it nothing. That includes `antigravity`: [its hooks](https://antigravity.google/docs/hooks) have a file format, input fields and tool names of their own, and any exit code but 0 lets the call through, 2 included. A guard written for Claude Code would block nothing there.

- **Merged, never replaced.** `settings.json` and `hooks.json` keep every other key and hook. A file that changes is copied first to `<name>.backup.on.<YYYY-MM-DD>`, and read again right before it is replaced. A file that is not valid JSON, has comments, holds a number JSON cannot express (`1e999`), or is a link stops the run before any agent is touched.
- **Written again as a whole.** A changed file comes out indented by two spaces. Its numbers keep their value as a double, not their spelling: `1e3` becomes `1000.0`.
- **Only its own.** `~/.local/share/dot-agent/hooks.json` records what dota added on this machine; it is not part of the profile. The next `dota hooks` takes out what the configuration no longer has, if it is still exactly as dota added it. A hook you edited stays as you left it and is reported, also when the configuration changes that hook: delete your version to get dota's. One that was already there before is never claimed.
- **Never run.** `dota hooks` looks at a script's permissions and nothing else.
- **What an agent lacks is named.** A hook is left out when the agent has no such event or handler type, or would ignore an `if:`, `args:` or `headers:` it depends on. Any other setting the agent lacks is dropped from the hook, and named.

#### When a guard fails

A hook that crashes or times out lets the call through, unless it has `onFailure: block`. Where that does nothing, dota keeps the hook and says so:

| Agent             | Where `onFailure: block` holds                                                                                                                                                   |
| :---------------- | :------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Claude Code       | Every event that can block                                                                                                                                                       |
| Codex             | Every event but `SessionEnd`, `Interrupt`, `PreModelRequest` and `PostModelRequest`. Codex 0.173 to 0.179 read it, though their documentation does not say so; older ones do not |
| Grok              | `PreToolUse` and `UserPromptSubmit`                                                                                                                                              |
| Amp, opencode, Pi | The events a block means something on, listed below                                                                                                                              |

A hook with `async: true` never blocks, in any agent.

- **Codex** has no lookahead, lookbehind or backreferences in a matcher, so a hook with one is left out.
- **Grok**, in its own file and in Claude Code's alike, skips a hook with `if:`, runs an `async` one in the foreground, and gives a `PreToolUse` hook without a `timeout` 5 seconds. A session starts there as `new` or `load`, never `startup`. A matcher that looks ahead or behind sees Grok's own tool names, such as `run_terminal_command`. dota names each hook this touches.
- **Grok** runs no hook of yours in an interactive session until you trust the folder (`/hooks-trust`), and none of Claude Code's when `~/.grok/config.toml` has `[compat.claude] hooks = false`. dota does not read that file.

### What the generated plugins do

They run `command` hooks on the events that have a real equivalent:

| Event                | Pi                                                  | Amp                    | opencode 2                              |
| :------------------- | :-------------------------------------------------- | :--------------------- | :-------------------------------------- |
| `PreToolUse`         | `tool_call`                                         | `tool.call`            | `execute.before`                        |
| `PostToolUse`        | `tool_result`                                       | `tool.result`          | `execute.after`                         |
| `PostToolUseFailure` | `tool_result` with an error                         | `tool.result`, `error` | `execute.after`, `error`; watches only  |
| `UserPromptSubmit`   | `input`                                             | `agent.start`          | none: it documents no way to reject one |
| `SessionStart`       | `session_start`, and `session_compact` as `compact` | `session.start`        | none                                    |
| `Stop`               | `agent_before_settle`                               | `agent.end`            | none                                    |
| `SessionEnd`         | `session_shutdown`                                  | none                   | none                                    |
| `PreCompact`         | `session_before_compact`                            | none                   | none                                    |
| `PostCompact`        | `session_compact`                                   | none                   | none                                    |

**The JSON on stdin** has Claude Code's field names: `session_id`, `cwd`, `hook_event_name`, and the event's own (`tool_name`, `tool_input`, `tool_use_id`, `tool_response`, `error`, `prompt`, `source`, `reason`, `trigger`, `stop_hook_active`, `last_assistant_message`). `transcript_path` comes from Pi alone, and is Pi's own format. `permission_mode` is never there.

- Tools carry Claude Code's names, and a matcher may use either: `Bash`, `Read`, `Write` and `Edit` everywhere; `Grep` and `Glob` in Pi and opencode; `WebFetch` and `WebSearch` in opencode. Any other tool keeps the agent's name.
- `tool_input` holds the agent's own fields plus `command` for a shell call and an absolute `file_path` for a file. `tool_response` is the agent's own result.
- A patch over several files runs the hook once per file, as `Write` for a new file and `Edit` for any other.
- Pi's `new` session is `clear`. Amp does not say how a session started, so it is always `startup`.
- Amp sends its plugins no event for tools that run on its servers: `Task`, `code_exec`, `skill` and the MCP servers of its own settings. No hook guards those.
- In opencode a shell command that exits non-zero is a finished call, so it runs `PostToolUse`.

**Exit code 2** blocks, with stderr as the reason. `{"decision": "block"}`, a `permissionDecision` of `deny`, and `{"continue": false}` do the same:

| Event              | What a block does                                                                                                  |
| :----------------- | :----------------------------------------------------------------------------------------------------------------- |
| `PreToolUse`       | The call does not run, and the model reads the reason                                                              |
| `PostToolUse`      | The reason is added after the result the model reads. The same for `PostToolUseFailure`, except in opencode        |
| `UserPromptSubmit` | The prompt is dropped, and you see the reason                                                                      |
| `Stop`             | The agent goes on with the reason, at most 8 times in a row in Pi and 5 in Amp. `{"continue": false}` lets it stop |
| `PreCompact`       | The compaction is cancelled                                                                                        |
| any other          | Nothing is blocked; you see the reason at `SessionStart`                                                           |

- `permissionDecision: ask` blocks as well, and says that a person should confirm. `allow` and `defer` let the call go on to the agent's own permission rules; Amp's API has no such answer, so a plugin with a `PreToolUse` hook answers `allow`. That skips no question, since [Amp asks for no approval](https://ampcode.com/docs/tools#permissions) before running tools. If you have a policy plugin of your own, try both together: Amp does not document whose answer wins. Without a `PreToolUse` hook the plugin does not listen to calls at all.
- `updatedInput` replaces the call's input, translated back to the agent's fields. When a call stands for several files that is impossible, so the call is blocked.
- `additionalContext` reaches the model: with the result for a tool call, with the prompt otherwise. So does plain text on stdout, for `SessionStart` and `UserPromptSubmit`.
- A hook that said no is heard even if it then crashes, hangs until its timeout, or prints other lines around its JSON. It counts from the moment it exits: a program it left running, which keeps its output open, delays the answer by a second at most.
- Any other exit code, a timeout or broken JSON is a failure: it is logged and the action goes ahead, unless the hook has `onFailure: block`.
- Timeouts default to 600 seconds, 30 for `UserPromptSubmit` and 1.5 for `SessionEnd`.
- Other output fields, such as `systemMessage` and `updatedToolOutput`, do nothing.

opencode 1 has another plugin API. The plugin loads there, runs no hook, and says so on stderr.

## Checking what is installed

```bash
dota list                     # every source, its filters, and what it installed
dota agents                   # which agents are here, and the install line for the rest
dota executables              # the same, for executables
dota install --dry-run        # what every step would do, touching nothing
```

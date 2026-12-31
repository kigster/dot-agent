---
name: dot-agent
description: "How to use `dota`, the command of the dot-agent gem that installs a machine's coding agents, skills, plugins, hooks and AGENTS.md from one private profile, and how to use the review labels on GitHub pull requests and issues with `pr-review-labels`. Use when adding, changing or removing a skill, plugin, agent, executable or global instruction, when something under ~/.agents or ~/.claude/skills must change, when `dota` prints an error, when submitting a pull request into the review cycle, and when setting, reading or lifting a review label or marking a pull request or issue completed."
---

# dot-agent

`dota` builds this machine's agentic environment from a **profile**: a private git repository at `~/.config/dot-agent/profile`. It copies what the profile lists into `~/.agents`, then links that into each coding agent.

## The one rule

Everything `dota` puts under `~/.agents` is a copy. Change the profile and install again; never edit the copy. `dota` leaves an edited copy alone from then on, so it stops following its source.

| To change                               | Edit in the profile                                    | Then                       |
| --------------------------------------- | ------------------------------------------------------ | -------------------------- |
| Which skills, plugins, agents and tools | `config/configuration.yml` (`dota configure --edit`)   | `dota install`             |
| The instructions every agent reads      | `config/AGENTS.md`                                     | `dota install --agents-md` |
| A skill or plugin of the user's own     | `src/skills/<name>/`, `src/plugins/<name>/`            | `dota install`             |
| Files the instructions point to         | `context/`                                             | `dota install`             |
| Hooks                                   | `hooks:` in the configuration, scripts in `src/hooks/` | `dota hooks`               |

Propose a change to the profile to the user before you make it: it reaches every machine they own.

## Slash commands

The user can type these. When they ask for the same thing in words, do what that skill says.

| Command                                                 | What it does                                                              |
| ------------------------------------------------------- | ------------------------------------------------------------------------- |
| `/dota-generate [REPO]`                                 | Create the profile, then its configuration                                |
| `/dota-install [agents] [skills] [executables] [hooks]` | Install those parts, or everything except hooks                           |
| `/dota-refresh`                                         | Move every source to its newest commit                                    |
| `/dota-list`                                            | Show every source and what it installed                                   |
| `/dota-concept [explain\|show]`                         | Open the diagrams of how `dota` works in the browser                      |
| `/dota-sdlc`                                            | Open the diagram of the review cycle and its labels                       |
| `/github-complete <number or URL>`                      | Work out what a pull request or an issue needs next, and do that one step |

Each is a skill of its own beside this one, in `../<name>/SKILL.md`.

## Commands

| Command                                        | What it does                                                         |
| ---------------------------------------------- | -------------------------------------------------------------------- |
| `dota list`                                    | Every source, its commit, and what it installed                      |
| `dota install`                                 | Install what the profile lists, and link it into every agent         |
| `dota refresh`                                 | Move every source to its newest commit and update skills and plugins |
| `dota agents [install\|update] [NAME...]`      | The coding agents: list them, install or update                      |
| `dota executables [install\|update] [NAME...]` | The same for command-line tools                                      |
| `dota config validate`                         | Check the configuration                                              |
| `dota local commit`, `push`, `pull`            | Save the profile and sync it between machines                        |
| `dota local clone REPO`                        | Get the profile onto a new machine                                   |

- Run any command that changes something with `-n` first. It prints what would happen and changes nothing.
- `dota COMMAND --help` lists the flags. `dota concept explain` explains the whole design.
- `--overwrite` replaces edited copies, after saving them under `~/.agents/.backups`. Ask the user before you use it.
- `dota local remove` and `dota local purge` take things off the machine. Run them only when the user asks for exactly that.
- Exit codes: 0 done, 1 something failed (look for the `✗` lines) or an option that does not exist, 2 or 64 wrong arguments, 65 `~/.agents` is a symlink, 78 the profile or its configuration needs fixing. The message says how.

## Submit a pull request into the review cycle

Labels show where a pull request is in its review. `pr-review-labels`, which the gem installs, sets them:

1. **Submit:** push, open the pull request, and run `pr-review-labels <url> complete`. `completed` says that the change is built, and tells other agents that it is ready for review.
1. **Review:** the reviewer runs `pr-review-labels <url> start`, reviews, then sets a verdict: `approved`, `passed` or `rejected`.
1. **Rejected:** answer every thread, fix, push, and run `pr-review-labels <url> addressed`. A rejection takes `completed` off; this sets `review-addressed` and puts `completed` back, which submits it again.
1. **Merge:** once it is approved or passed, labelled `low-risk-ai-mergeable`, every thread is answered and CI is green, it is merged. A block (`review-rejected`, `review-opsec-issue`) must be lifted first, by the reviewer who set it, and `human-should-merge-this` needs a yes from the user. Then `pr-review-labels <url> merged` marks the pull request, and the issue it closes.

To find out what a pull request or an issue needs next, and do it: `/github-complete <number or URL>`. To see the cycle as a diagram: `/dota-sdlc`.

Never set a verdict on your own pull request, and never take off a label another agent set, except through these commands: `start` takes `review-addressed` off, and `verdict rejected` takes `completed` off.

- Every label command, its exit codes and its errors: [`references/pr-review-labels.md`](references/pr-review-labels.md)
- What the implementer and the reviewer each do, step by step: the `pr-review-cycle` skill, when it is installed.

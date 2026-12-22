---
name: unload-unused
description: Switch off every Claude Code plugin and skill that no session transcript records as used, to shrink the context every session starts with.
disable-model-invocation: true
---

# Unload unused skills and plugins

Every loaded skill and plugin costs context in every session, used or not. `scripts/unload_unused.rb` (beside this file) reads the session transcripts under `~/.claude/projects`, counts what was invoked, and switches the rest off in `~/.claude/settings.json`: a plugin through `enabledPlugins`, a standalone skill through `skillOverrides`. It deletes no skill or plugin, and it backs the settings file up before each change.

It needs Ruby 3.1 or newer. It reads faster with `rg` (ripgrep) and works without it.

## Steps

1. **Dry run.** Run `ruby <this skill's directory>/scripts/unload_unused.rb -n`. Done when the report shows an `Evidence:` line and the `UNLOAD` and `KEEP` groups.
2. **Review every `UNLOAD` line** for use the transcripts cannot show (see "What the evidence misses"). Add each such name, as a glob, to `~/.claude/unload-unused.keep` (one per line, `#` for comments) when it should stay for good, or pass `--keep GLOB` for this run only. Done when a second dry run lists under `UNLOAD` only what the user is content to lose.
3. **Unload.** Run the script without `-n`. Done when it prints `Unloaded N items` and the backup path (none when there was no `settings.json` yet).
4. **Report** to the user: how many plugins and skills were unloaded, the backup path, what was kept by the review in step 2 and why, and the leftovers from "Out of reach".

The change reaches new sessions only; the running one keeps what it loaded.

When the script stops, it prints one line that says why and changes nothing. It refuses when the transcripts record no use at all, as on a new machine or after the history moved: that is no evidence that anything is unused. Tell the user, and do not work around it.

## Reading the verdicts

| Reason in the report | Meaning |
| :-- | :-- |
| `used N times` | Invoked by name (for a skill, its directory's name or the `name` in its frontmatter): as a skill, a slash command, an agent type, or a tool of the plugin's MCP server |
| `works through hooks or a language server` | A plugin that acts without being called, so it leaves no trace; always kept |
| `belongs to X, which is used` | `X-something` beside a used skill `X`; a family is kept whole |
| `named in CLAUDE.md` | An instruction file (`~/.claude/CLAUDE.md`, `~/.agents/AGENTS.md`, any `--instructions FILE`) names it in backticks or as `/name` |
| `installed N days ago, too new to judge` | Inside the grace period (`--grace-days`, 14 by default) |
| `kept by GLOB` | Matched the keep file or `--keep` |
| `never used` | None of the above: unloaded |

## What the evidence misses

- **Age.** Transcripts are pruned after `cleanupPeriodDays` (30 by default), and the `Evidence:` line says how far back they reach. "Never" means "not in that window": a tool used once a year looks unused.
- **Routing.** A skill that another skill sends the agent to (`postgres-schema` routes to `postgres-analytics`) is unused until the day it is needed. Keep the family: `postgres-*`.
- **Today's task.** A plugin the current work is about to need (Stripe before a billing project) has no history yet.

## Undo

- Everything from the last run: `unload_unused.rb --restore-backup`; with `-n` it only lists what it would put back. It restores the entries that run changed and keeps every later edit to `settings.json`. Run it again to undo the run before.
- The whole file as it was: the backup, `settings.json.unload-unused-backup.<time>`. Copying it back by hand drops every later edit.
- One item: remove its line from `enabledPlugins` or `skillOverrides` in `~/.claude/settings.json`, or flip it in `/plugin` or `/skills`.

`dota install` and `dota refresh` leave `settings.json` alone, so an unload survives them. To stop a source being installed at all, remove its entry with `dota configure --edit`.

## Out of reach

The script leaves these alone; mention the ones that apply in the report:

- **claude.ai connectors** (`mcp__claude_ai_*` tools): switched off one by one at claude.ai, or all at once with `disableClaudeAiConnectors`.
- **Skills synced from claude.ai** (`anthropic-skills:*`): all or nothing, with `syncClaudeAiSkills: false`.
- **Plugins synced from claude.ai**: the script switches each off locally as `name@synced`; disabling it at claude.ai stops the download as well.
- **Bundled skills** that ship with Claude Code: all at once with `disableBundledSkills`, or one at a time with an `"off"` entry in `skillOverrides`.
- **Project skills** in a repository's own `.claude/skills`.

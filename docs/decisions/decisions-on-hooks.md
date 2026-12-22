# Decisions on hooks

`dota hooks [AGENT...]` installs the hooks a profile declares into each coding agent. [CONFIGURATION.md](../../CONFIGURATION.md#hooks) documents the section, the agents' files and the plugins' translation.

## Declaring

- One `hooks:` section in the configuration, in the format Claude Code and Codex share: event, matcher group, handler. Both validators refuse an unknown event or key, a matcher that is not a regular expression, and `if:` outside tool events, because the agents ignore those silently.
- Scripts live in the profile's `src/hooks/`. `script:` is the one key dota adds to the format; an agent's file gets the absolute path in the profile. Nothing is copied, so an edited script needs no second run.
- `dota install` does not install hooks: they run programs, so they have a command of their own.

## Installing

```mermaid
flowchart LR
  C[hooks: section] --> D[drop what the agent lacks, name it]
  D --> P[plan every file]
  P --> R[record on this machine]
  R --> W[back up, read again, replace atomically]
```

- Native targets are Claude Code and Codex. dota never writes Codex's trust; it points at `/hooks`.
- Grok reads `~/.claude/settings.json` by itself, so its own file holds only the hooks that one does not. The file decides that, not the record. What Grok will not run there is reported like everything else an agent lacks.
- Amp, opencode and Pi run plugins, so they need `--typescript`, which generates one self-contained file each. Only events with a documented equivalent are mapped. opencode 1 is not supported.
- A guard that is missing, or that lets a call through, is never a surprise: where `onFailure: block` does nothing, the hook stays and the report says what happens when it fails.
- Codex reads `onFailure`, by its source; its documentation is silent. dota writes it, except where Codex would skip the hook for it.
- A generated plugin sides with the hook that said no, whatever happened to that hook afterwards.
- The Amp plugin listens to tool calls only when there is a `PreToolUse` hook, because its API makes it answer each one.
- Antigravity gets no hooks. It ignores exit code 2 and has its own input, output and tool names, so a guard would let everything through; it would need a translating wrapper around every script.
- A setting an agent lacks is dropped and reported. A hook that would mean something else without it (`if`, `args`, `headers`) is left out whole.
- Existing files are merged into, never replaced. Every file is planned before the first is written, so one that cannot be read stops the run with nothing changed. Links are not followed.
- A plugin file is dota's only while its content is what dota wrote.

## Recording

- What dota added to which file is recorded in `~/.local/share/dot-agent/hooks.json`, on the machine. It is never in the profile and never committed.
- The record is saved before the file it is about, so an interrupted run leaves no hook that nobody owns.
- Only an entry that is recorded and unchanged is ever removed. An identical one that was there first is not claimed, and an edited one becomes its user's. An edited one also stands for whatever the configuration makes of that hook later, so nothing runs twice.
- `Hooks#remove` takes back everything and needs no profile. `dota local remove` lists the hooks with the rest and calls it first, because hooks run scripts of the profile, which goes last. A hook somebody edited stays. The list names every hook that stays and runs something in the profile, whoever wrote it and however the path is spelled, because an agent may refuse tool calls once the script is gone.
- Taking a hook out rewrites the settings file as JSON indented by two spaces, with every value kept and a dated backup beside it.

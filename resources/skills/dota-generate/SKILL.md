---
name: dota-generate
description: "Create your private dot-agent profile, the git repository everything is installed from, then its configuration."
argument-hint: "[REPO]"
disable-model-invocation: true
---

# /dota-generate

Create the user's profile with `dota local generate`, then its configuration with `dota configure`.

1. Run `dota local generate -n`, with the repository the user named after it, if any. Without one it is `dot-agent-$USER`.
1. Show the user what it would create and where it would push, and ask whether to go on. It creates a **private** repository on GitHub.
1. On a yes, run the same command with `-y` in place of `-n`.
1. Ask which configuration to start from: the names after `--flow` in `dota configure --help`. Run `dota configure --flow <name>` for the one they pick. `manual` asks its questions at a terminal, so give the user that command to run themselves.
1. Report where the profile is, and offer `/dota-install`.

When a profile exists already, `dota` says so and changes nothing. Do not delete it to try again: offer `dota configure --edit`.

How `dota` works, and what never to edit by hand: the `dot-agent` skill.

---
name: dota-generate
description: "Create your private dot-agent profile, the git repository everything is installed from, then its configuration."
argument-hint: "[REPO]"
disable-model-invocation: true
---

# /dota-generate

Create the user's profile with `dota local generate`, then its configuration with `dota configure`.

1. Look for a profile: the folder `~/.config/dot-agent/profile`. With one there, stop, and see below.
1. Run `dota local generate -n`, with the repository the user named after it, if any. Without one it is `dot-agent-$USER`.
1. Show the user what it would create and where it would push, and ask whether to go on. It creates a **private** repository on GitHub.
1. On a yes, run the same command with `-y` in place of `-n`.
1. Ask which configurations to start from: the names after `--flow` in `dota configure --help`. Several languages and agents can be combined. Run `dota configure --flow <name>,<name>` for the ones they pick. `manual` asks its questions at a terminal, so give the user that command to run themselves.
1. Report where the profile is, and offer `/dota-install`.

**With a profile there already**, `dota local generate` does not make a new one: it publishes the one that is there to the repository you name. `dota configure --flow` then replaces its configuration, and keeps a backup. So run neither unless the user asks for exactly that, after you showed them the dry run. To change what is installed, offer `dota configure --edit`. Never delete a profile to try again.

How `dota` works, and what never to edit by hand: the `dot-agent` skill.

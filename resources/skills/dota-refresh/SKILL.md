---
name: dota-refresh
description: "Move every dot-agent source to its newest commit and update the installed skills and plugins."
disable-model-invocation: true
---

# /dota-refresh

1. Run `dota refresh -n`, and tell the user in a few lines what would move.
1. Run `dota refresh`.
1. Report which sources moved, which skills and plugins changed, and every `!` and `✗` line.

It runs no installers, and it leaves the skills about `dota` itself as they are: those follow the gem, with `dota install`. For newer agents and tools, offer `dota agents update` and `dota executables update`. A copy the user edited is left alone; say which.

How `dota` works, and what never to edit by hand: the `dot-agent` skill.

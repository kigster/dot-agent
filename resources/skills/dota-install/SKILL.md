---
name: dota-install
description: "Install what your dot-agent profile lists: everything, or only the agents, skills, executables or hooks you name."
argument-hint: "[agents] [skills] [executables] [hooks]"
disable-model-invocation: true
---

# /dota-install

Install what the profile lists. The arguments name the parts; run one command for each, in this order:

| Argument      | Command                                  |
| ------------- | ---------------------------------------- |
| none          | `dota install`, everything except hooks  |
| `agents`      | `dota agents install`                    |
| `executables` | `dota executables install`               |
| `skills`      | `dota install --skills --no-executables` |
| `hooks`       | `dota hooks`                             |

1. Refuse any other argument, and name the four there are.
1. Run each command with `-n` first, and tell the user in a few lines what it would change.
1. Run it for real. The user asked for the install, so ask first only when the preview would replace something of theirs.
1. Report what was installed, every `!` line and every `✗` line. A `✗` means that part failed, and the command exits 1.

- Never add `--overwrite` by yourself: it replaces copies the user edited.
- `dota install` may end by naming two commands that save the profile. Pass them on; do not run them unasked.
- With no profile it exits 78. Offer `/dota-generate`, or `dota local clone REPO` when they have one on another machine.

How `dota` works, and what never to edit by hand: the `dot-agent` skill.

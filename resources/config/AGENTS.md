# Instructions for every coding agent

These are the generic instructions dota installs at `~/.agents/AGENTS.md`. Your profile's `config/AGENTS.md` follows them, and where the two disagree, the profile wins.

## Working in a repository

- Read the project's `README.md` and `AGENTS.md` (or `CLAUDE.md`) before changing files, and follow its conventions.
- Keep local edits you did not make. Ask before discarding anything you cannot restore.
- Keep credentials and personal details out of commits, code and examples.
- Ask before an irreversible change, and before contacting anyone on the user's behalf.
- Run the project's checks before calling work done, and report any that could not run.

## Examples and placeholders

- Use invented or historical identities, such as `Alan Turing <alan.turing@manchester.edu>`, never a real person's name or address.
- If `~/.agents/context/forbidden-identities.md` exists, never use the names and addresses it lists.

## Context

- `~/.agents/context/` holds what the user wants every agent to know. Read it when a task depends on who the user is or how they work.

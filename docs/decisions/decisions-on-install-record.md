# Decisions on the install record

`dota` replaces and deletes files in a person's home directory. The install record says which ones are its own.

## The record

- `~/.agents/.dot-agent-installed.csv`, on the machine and never committed. It is the only record of what this machine has. There is no migration from the earlier JSON one: the next install records every copy that still matches its source.
- Columns: `path`, `kind` (`file` or `link`), `sha256` (files), `target` (links), `written_by` (files). A header row, sorted by path, written atomically.
- A row for every file the copy step writes and every link the link step makes. An identical copy or a correct link that was already there is recorded too.
- `written_by` is `dota`, or `unknown` for a file that was there with the content `dota` would have written. That may be the only copy of somebody's work, so `dota` never deletes or overwrites it: `install`, `refresh` and `local remove` move the whole item to `~/.agents/.backups`, under its dated name, and say so. It becomes `dota` only when `dota` writes the item. A record without the column counts every file as `unknown`, but for `AGENTS.md`, which is recorded only when written.
- `path` is relative to the home directory. What `AGENTS_DIR`, `CLAUDE_DIR`, `CODEX_HOME` or `XDG_CONFIG_HOME` puts outside it is recorded by its absolute path. An absolute path inside the home directory is refused, so every file has one spelling.
- `--dry-run` writes nothing. A run narrowed by `--skills` and the like changes only the rows of the parts it covers. The record is saved after each part, and after an error.
- A folder is erased or replaced by renaming it aside first, so a run killed in the middle leaves no half skill that would pass for an edited one. What it leaves is hidden and carries its process id; the next run clears it away once that process is gone.

## What it is trusted for

- An item (a skill, a plugin, a context entry, a script) is unchanged when its files are exactly its rows: each SHA-256 matches, nothing is missing and nothing was added. Only then may `refresh` update it, or a run remove it when its source is gone. Empty folders do not count.
- An edited file keeps its recorded SHA-256, so it never matches again. An edited item its source no longer has is reported once and forgotten: from then on it is the person's own.
- Every row is untrusted. A file with one malformed line (a path that climbs, an unknown kind, a bad digest, a path twice) or one file outside `AGENTS.md`, `context/`, `skills/`, `plugins/` and `bin/` of `~/.agents` is refused whole, with exit 78. So is one inside a `.git`.
- A link is acted on only when it is an instruction link, or is in `~/.claude` or its `skills`, `commands`, `agents` or `plugins`, and leads into `~/.agents`. Any other link row is kept and ignored rather than refused, because a run with another `CODEX_HOME` writes such rows.

## Removing an installation

- It refuses unless `origin` can give back everything in the profile. A deletion cannot be undone, so anything that cannot be answered counts as no.
  - Commits and tags: it contacts `origin`, and refuses when that fails, when a branch, stash or HEAD has a commit `origin` lacks, or when a tag here is not there with the same message. A rewritten, emptied, deleted or replaced `origin` is refused this way. It asks again after the question. `-n` uses no network and says that it did not ask.
  - Files: it compares every file on disk, byte for byte, with what a new clone of HEAD would hold, without the profile's own git configuration. It does not ask git which files matter, because git calls a file clean when a filter, an ignore rule or a flag in its index hides what is in it. Only line endings, the text git writes into `$Id$`, permissions, empty folders and the case of a name may differ.
  - Nothing is checked out for that: a filter of the person's own may decrypt a file, and its text must not reach a second place on disk. It is read through a pipe from a scratch repository beside the profile, which only its owner may enter, holds no file but copies of `.gitattributes`, and is removed on every exit. A hard kill leaves it, and the next run clears it away.
  - The exceptions are the schema copy, `.DS_Store` and the backups `configure` makes of `configuration.yml`.
  - A file git-lfs keeps always refuses: only the real `origin` knows whether it has the text, and git-lfs would find it on this machine.
  - Also refused: git hooks (any file in `.git/hooks` but the samples), submodule repositories left in `.git/modules`, other worktrees of the profile, an `origin` inside the profile, no `origin`, no repository.
- It is `dota local remove`, alias `r`. It lists everything it will remove, including the configurations `configure` moved aside, which nothing else holds, then asks once, with No as the default. `-y` skips the question; no terminal without `-y` or `-n` is a usage error (64).
- It works file by file. Each file and link is compared with its row again right before it is deleted. What was edited or added, what is reached through a symbolic link, and what the list did not show stays; so does the folder it is in.
- The hooks `dota hooks` added go first, under the rules of [decisions-on-hooks.md](decisions-on-hooks.md). Hooks that changed between the list and the removal stop it, and a settings file that cannot be read refuses it before anything goes.
- The folders recorded files were in are removed when they are empty, deepest first, with the top folders the copy step makes, then `~/.agents`. An empty folder somebody made, backups, the work directory, the remote repository, the coding agents and the executables stay. So do folders outside `~/.agents` that the link step had to create.
- A file that `install` moved aside for a link stays under its dated name, and the run says where it is. Nothing is moved back.
- The record keeps the rows of what was kept, and goes when there are none.
- It needs git 2.29 or newer, and refuses with an older one before anything else.
- Before the first file goes, the profile is set aside under a hidden name and compared once more, so that a file saved in it meanwhile is not lost, and again right before it is deleted. Anything new puts it back and stops the run. When something else was made in its place by then, it stays under the hidden name, and the run says so. After a hard kill the next run puts it back; until then every command that needs the profile names the hidden one. What remains is a program that has a file or folder of the profile open: a shell or an editor whose working folder is in the profile follows it to its hidden name, and what it writes there after the last comparison is deleted.
- `dota install` finishing between the list and the removal stops the removal, since the list is no longer true.
- The profile goes last, renamed again before it is deleted, so a run that stops can be repeated. A profile that is a link to a checkout loses the link and keeps the checkout.

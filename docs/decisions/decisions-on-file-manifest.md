# Decisions on the file manifest

`config/file-manifest.csv` in the private profile lists every file `dota` installs. It is committed and shared by every machine.

## What it is for

- The configuration alone decides what is installed. The manifest never blocks anything.
- It makes a change visible: a skill that appears upstream, and a machine that is behind the others.
- What this machine really has is another file, [the install record](decisions-on-install-record.md). After a pull the manifest may describe newer files than are here, so it cannot say what was edited here, and `remove` does not use it.

## The file

- Columns: `path`, `sha256`, `source`. A header row, sorted by path, written atomically, regular files only.
- `path` always starts with `.agents/`, also on a machine whose `AGENTS_DIR` is elsewhere, because the list is shared.
- `source` is the source's name in the configuration. `context/` and `AGENTS.md` are `profile`, the helper scripts `dot-agent`.
- It lists what the sources hold, never what somebody edited on one machine.
- Every row is untrusted: a path outside the folders `dota` installs into, or any other malformed line, refuses the file (exit 78) before anything is fetched.

## Install and refresh

- `install` leaves a skill or plugin of a fetched source, or of the gem, as it is once it is there, whoever put it there, and leaves its rows. `refresh` updates installed ones nobody edited, and their rows. `install --overwrite` replaces them, saving an edited copy first.
- What the profile holds itself follows it on every `install`, unless the installed copy was edited: `AGENTS.md`, `context/`, and the skills and plugins of `local:` sources. So `dota local pull` and `dota install` bring a skill changed on one machine to the next. The helper scripts follow the gem.
- With no manifest yet, everything is listed without a warning.
- A skill or plugin it does not list gets one bold yellow warning with its source, is installed, and is added.
- Installed skills that are not what it lists are named once, at the end, with `dota refresh` and `dota install --overwrite`.
- A source or skill dropped from the configuration loses its rows. A source this machine could not fetch, or whose command it did not run, keeps them. A run narrowed by `--skills` and the like changes only the rows of the parts it covers.
- It is written once, after everything was copied. `--dry-run` writes nothing.
- `install` offers to commit it, with the rest of the profile.

## Two machines

- The profile's `.gitattributes` gives it git's `union` merge, which keeps the lines of both sides. The rule is in the profile template, and is added with the first manifest to a profile that has none for it.
- So the reader accepts several rows for one path, rows out of order and a second header. The next run writes one row per file.
- A file with conflict markers is refused, and the message says which lines to delete.

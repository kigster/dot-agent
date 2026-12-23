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
- A skill that another source brings than before follows the new source on `install`, unless the installed copy was edited. Its rows name the new source either way. That holds also when both sources stay configured and a filter moved it. While the old source cannot be read, it may still have the skill, so nothing changes.
- A machine changes the rows of an item only when it wrote the item in this run, or when there are none. Machines may differ for good (two versions of the gem, a command that ran on another day, a source that could not be fetched), and rows taken from each one's own sources would change on every run.
- Only a machine that read a source in this run adds or drops the rows of its items. To one that did not (`--no-sources`, a failed `git pull`), a skill without rows may be one the source dropped, so it is not listed and not warned about.
- Files the profile's git ignores are not listed: no other machine gets them.
- A part (`skills/`, `plugins/`) with no rows yet is listed without a warning.
- A skill or plugin it does not list gets one bold yellow warning with its source, is installed, and is added.
- Installed skills that are not what it lists are named once, at the end, with the command that helps: `dota install --overwrite` for those of a repository ([decisions-on-recorded-commits.md](decisions-on-recorded-commits.md)), and `dota refresh` as well for the others. What comes with the gem, the profile or a source's command is named apart, since `refresh` does not change it. `install` also names those not at the recorded commits, and gives the number of the other updates that `refresh` would bring.
- A source or skill dropped from the configuration loses its rows. A source this machine could not fetch, or that printed a ✗, keeps them, and so does an item that this machine's gem or command does not have, since another's may. A run narrowed by `--skills` and the like changes only the rows of the parts it covers.
- It is written once, after everything was copied. `--dry-run` writes nothing, and says that it would change.
- `install` offers to commit it, with the rest of the profile.

## Two machines

- The profile's `.gitattributes` gives it git's `union` merge, which keeps the lines of both sides. The rule is in the profile template, and is added with the first manifest to a profile that has none for it.
- So the reader accepts several rows for one path, rows out of order and a second header. No row says which version it belongs to, so both stay until a run that read the source lists what that has, one row per file. Until then a copy of either version counts as listed.
- `dota local pull` does not stop for it, and merges it by the same rules without git's driver. [decisions-on-profile-setup.md](decisions-on-profile-setup.md) has them.
- A file with conflict markers is refused, and the message says which lines to delete.

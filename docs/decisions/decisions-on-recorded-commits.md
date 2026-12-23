# Decisions on recorded commits

`config/source-commits.csv` in the private profile holds the commit of each `repo:` source. `dota install` uses the recorded commits, and `dota refresh` moves them.

## What it covers

- A record is about files: two machines with one profile can have the same skills and plugins from a repository, whenever each was installed.
- Commands (`type: command` and `framework`), agents and executables are not covered: what an installer fetches is up to its author, and `dota` has no version to name. The gem's own skills follow the version of the gem.
- It does not make two machines identical. A skill may bring something that differs by operating system.

## The file

- Columns: `source`, `repo`, `commit`, `recorded_at` (UTC, a year of four digits). A header row, sorted, written atomically, once every source was handled. `--dry-run` writes nothing.
- It is a file of its own, beside [the file manifest](decisions-on-file-manifest.md). The manifest lists files and decides nothing; this file decides what is installed. Deleting the manifest loses nothing, and deleting this file lets the next machine choose.
- `repo` is the address with any password masked. A row counts only for the address the source has now, so a changed `repo:` drops the record, and the source is cloned again. The clone keeps the address as the configuration spells it (`dota.address`), since git makes a relative path absolute. A clone made before that setting counts as current when its `remote.origin.url` ends with the relative path, so it is not cloned again.
- There is no `ref:` in the configuration. A source follows the default branch of its repository.
- Every row is untrusted: a commit is a full hash, never a branch or an option. A malformed file or one with conflict markers is refused (exit 78) before anything is fetched.

## Install and refresh

- `install` checks out the recorded commit in the work directory. It asks the network only for a commit the clone does not have. `--refetch` clones again and keeps the record.
- An installed skill or plugin stays as it is, also when the recorded commit moved. `install` names in one line those not at the recorded commits, whether older or newer, and names `dota install --overwrite`, which installs the recorded commit and saves an edited copy first. It does not name `refresh` there, because that moves the record on for every machine.
- A source without a record gets one: the commit its clone is at, or the newest for a new clone.
- `refresh` fetches, checks out the newest commit of the default branch, also after a force push, and records it once the source was installed. A commit that nothing can be installed from is not recorded.
- A recorded commit that is gone upstream is a `✗` that names the source and `dota refresh`. Nothing else is installed in its place. A machine that still has the commit goes on using it.
- `dota list` shows the commit, and what differs: another commit is recorded, the installed items that are not at it, by name, or the last fetch saw newer ones. It asks no network.

## Two machines

- `dota local pull` does not stop for the file (`SharedFiles`), committed or not, and git merges it with its `union` driver, by a rule in the profile's `.gitattributes`. Either way both rows of a source stay. The one recorded last counts, on every machine, and the next run writes one row. The commit breaks a tie.
- "Recorded last" and not "the newer commit", because after a force push the right commit may be the older one.
- A new row is always later than the one it replaces, whatever the clock says. So a row from a machine whose clock runs ahead wins only until the next `refresh` that moves the source. The row after one of the last second of 9999 gets that second too, and takes its place.

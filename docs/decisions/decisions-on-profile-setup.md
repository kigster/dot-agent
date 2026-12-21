# Decisions on setting up a profile

The gem ships an opinionated configuration and some skills of its own. Everyone who uses it is expected to make that configuration their own. Four commands get there, each with one job:

```mermaid
flowchart LR
  G["dota generate REPO [DIRECTORY]"] --> C["dota configure"]
  C --> I["dota install"]
  I -->|success| O["offer: commit and push the profile"]
  I --> R["dota refresh, later"]
```

## `dota generate REPO [DIRECTORY]`

- REPO is required. It is `NAME` or `OWNER/NAME`, created as a private GitHub repository through `gh`, or a git address of an existing empty repository, pushed to instead. It replaces the old `generate [NAME] [REMOTE]` pair.
- REPO is an address when it holds a colon or starts with `/`, `./`, `../` or `~`. A name that ends in `.git` is refused, since it is a path typed without `./`.
- DIRECTORY is optional and defaults to `${XDG_CONFIG_HOME:-~/.config}/dot-agent/profile`. It replaces `--directory`. Passing it together with `--profile` is a usage error.
- It creates the profile repository and nothing else: `git init`, the files of `resources/profile/`, the schema, one commit (`Start my dot-agent profile`), then the remote, and a push. It writes no `config/configuration.yml`.
- It asks nothing. Running it is the consent, so it has no `-y`. `-n` prints what it would create, commit and push, and touches nothing.
- `--flow`, `--answers` and `-y` move to `configure` unchanged.
- It keeps its guarantees: it never writes over anything but an empty directory, needs a git identity and a signed-in `gh` (for a GitHub REPO) before it writes, and removes what it made when a step before the commit, or the commit itself, fails. When creating the repository or pushing fails after the commit, the committed profile stays (the repository may already exist on GitHub), and it prints the one command that finishes the publication.
- Its last lines name the next step, `dota configure`.

## `dota configure`

- It needs a profile and refuses without one, naming `dota generate REPO`.
- It writes the profile's `config/configuration.yml` from the configuration the gem ships (`resources/configuration.example.yml`), shaped by the person's answers. The configuration file is validated against the schema and by `Sources` before it is written.
- An existing `config/configuration.yml` that differs from the new one is copied first to its `BackupName` (`configuration.yml.backup.on.<YYYY-MM-DD>`); one that is already the same is left alone. The new file is written beside the old one and renamed over it.
- When the existing configuration has sections the shipped one does not (added by hand), it names them before writing and says they stay only in the backup.
- `-y` copies the whole shipped configuration as it is, then opens it in the editor (at a terminal; without one it only copies).
- Without `-y`, it walks the shipped configuration block by block. For each block that installs something it says what the block is for, then asks one question:
  1. keep it as it is,
  2. remove its filters and install everything it offers (only for a block with `include_*` or `exclude_*` filters),
  3. drop it entirely.
- The blocks are each source, each skill of a source that lists its skills (the gem's own `bundled` source), and each executable. Agents are one multiple-choice question, "which coding agents do you use?", whose answers fill `agents:` with their `name`, `exists` and `installer` lines.
- After the last block it asks whether to add more sections. YES opens the editor on the configuration it just wrote, already narrowed.
- Explanations come from a mapping file in the gem (`resources/configuration.topics.yml`): one entry per source, skill, executable and agent, with a one-line purpose and, for agents, the `exists` and `installer` lines. The questions are derived from the shipped configuration and this file, never written by hand. A block with no entry in the file fails a spec.
- `--flow` chooses how the walk runs: `custom` (the default at a terminal) asks every question; `curated` keeps every block as shipped; `minimal` drops every block. `--answers FILE` answers from a file, and a file that is a whole configuration is used as it is.
- The answers are saved in the profile as `.dota.customizations.yml`, in the `--answers` format. A later `dota configure` asks again, with the saved answers as the defaults. `-y` without `--flow` answers nothing, so it leaves the saved answers alone.
- `--edit` skips the walk: it opens the existing configuration in the editor and validates it, as `configure` did before. `--with EDITOR` chooses the editor in every mode.
- `configure` never commits.
- Without a terminal and without `-y`, `--flow` or `--answers`, it stops with a usage error that names what works there: `-y`, `--flow curated` or `minimal`, and `--answers FILE`.

## `dota install`

- It refuses before any side effect while there is no profile (naming `generate`) or no `config/configuration.yml` (naming `configure`).
- After a successful run that changed the profile's working tree, or left commits unpushed, it lists the changed paths (`git status --short`) and offers at a terminal to commit (`Update my dot-agent profile`) and push to `origin`. `-y` accepts. `-n` and a run without a terminal only print the two commands. A commit or push that fails after YES exits 78 with the command to retry.

## Not kept

- No compatibility with the old `generate [NAME] [REMOTE] --directory --flow --answers` form: 1.0.0 is not released, so the move breaks no one.

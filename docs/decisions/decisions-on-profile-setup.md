# Decisions on setting up a profile

The gem ships an opinionated configuration and some skills of its own. Everyone who uses it is expected to make that configuration their own. Four commands get there, each with one job:

```mermaid
flowchart LR
  G["dota local generate [REPO] [DIRECTORY]"] --> C["dota configure"]
  C --> I["dota install"]
  I -->|success| O["offer: commit and push the profile"]
  I --> R["dota refresh, later"]
```

## `dota local generate [REPO] [DIRECTORY]`

- Without REPO it creates the private GitHub repository `dot-agent-${USER}`. When `USER` is unset, or that is not a repository name, it is a usage error that asks for a name.
- REPO is `NAME` or `OWNER/NAME`, which is `git@github.com:OWNER/NAME.git`, or a git address. Both take one path from there. An https address stays https.
- The owner of a bare `NAME` is `git config github.user`, then `git config user.username`, then the account `gh` is signed in as, never `user.name` or `user.email`. When none of them says, it is a usage error (64) that asks for `USER/REPO`; a value in git's settings that cannot be a username is named as the cause and not skipped.
- What REPO is decides what happens, and it is looked at before anything is written:
  - It does not exist: on github.com it is created, private, through `gh`. On another host, which `dota` cannot create it on, that is an error.
  - It is blank: ask, then push. `-y` agrees.
  - It holds a `dota` profile (its `.dot-agent.yml`, configured or not): ask, then clone it. `-y` agrees.
  - It holds anything else: ask, then overwrite its default branch with a force push that fails if the branch moved since. No is the default. `-y` does not agree, since what is lost cannot be brought back. Other branches and tags stay.
  - It is public, or internal to an enterprise: an error that prints the command that makes it private.
- What was looked at is what is pushed to: every `gh` call names github.com, whatever `GH_HOST` says, and a push that git's `pushurl` or `pushInsteadOf` sends to another repository is refused before anything is written, and again right before the push.
- Only `gh` can tell whether a repository is public, and only on github.com, which `ssh -G` finds behind an alias. When it does not answer, or the repository is on another host, a person at a terminal decides, and `-y` does not. A repository on this machine is not in doubt.
- A profile that is in the directory already is published as it is, so the same command finishes a run that could not push. Anything else in the directory is refused.
- REPO is an address when it holds a colon or starts with `/`, `./`, `../` or `~`. A name that ends in `.git` is refused, since it is a path typed without `./`.
- DIRECTORY is optional and defaults to `${XDG_CONFIG_HOME:-~/.config}/dot-agent/profile`. Passing it together with `--profile` is a usage error.
- It creates the profile repository and nothing else: `git init`, the files of `resources/profile/`, the schema, one commit (`Start my dot-agent profile`), then the remote, and a push. It writes no `config/configuration.yml`.
- It asks only about a repository that exists. Creating one asks nothing: running the command is the consent. `-n` prints where it would push and what depends on what is there, and does not look at the repository.
- It keeps its guarantees: it never writes over anything but an empty directory, needs a git identity before it writes, and removes what it made when a step before the commit, or the commit itself, fails. When creating the repository or pushing fails after the commit, the committed profile stays (the repository may already exist on GitHub), and it prints the one command that finishes the publication, and its https form when only the push over ssh failed.
- Its last lines name the next step, `dota configure`.

## `dota configure`

- It needs a profile and refuses without one, naming `dota local generate`.
- It writes the profile's `config/configuration.yml` from the configurations the gem ships, shaped by the person's answers. The configuration file is validated against the schema and by `Sources` before it is written.
- Every question about a choice is a multiple choice, except yes or no. At a terminal the first is which configurations to start from: Ruby, Python, JS/TS, Rust, Go, C++, Claude Code, Codex, Gemini Neon, Minimal, Complete, or Select manually. `--flow` answers it, with commas between several: `ruby`, `python`, `javascript`, `rust`, `go`, `cpp`, `claude-code`, `codex`, `gemini-neon`, `minimal`, `curated` (Complete) or `manual`. There is one flag, not one for the file and one for the questions, so no two can disagree.
- The first nine are files in `resources/configurations`, taken whole. Each is small, differs from the others, needs no credential, names nobody, and installs the profile's own `src/skills`. Sources come from the vendor, or from a third party that the file names, with a licence and nothing that runs behind your back; each installer is the vendor's own line with its page cited. Specs run every one, every pair and all of them together through both validators.
- Several of the nine are merged (`Merger`). An entry they share is in the result once, and a source installs what any of them wanted from it. The same name for two different things is an error, not a guess. Minimal, Complete and Select manually are about the whole configuration, so each stands alone, and a wrong combination is asked again.
- A configuration that names no coding agent (Ruby, Python, JS/TS, Rust, Go, C++, Complete) is followed by the agents question at a terminal. Under `-y`, or with nobody to ask, it keeps the agents the last run was given and says so. `-y` without `--flow` answers nothing, so there Complete is taken as it ships. An answers file may name the agents of any of the nine, and nothing else: their sources are not blocks, so choosing blocks there is refused.
- Gemini Neon installs Google's Antigravity CLI (`agy`), which individual accounts use instead of Gemini CLI. A configuration cannot choose the model. Neon is what `agy` starts on where the plan includes it, so `configure` prints that, and that `/model` changes it.
- Complete is `resources/configuration.example.yml`. Minimal is that file with every block dropped. Select manually picks from it.
- An existing `config/configuration.yml` that differs from the new one is copied first to its `BackupName` (`configuration.yml.backup.on.<YYYY-MM-DD>`); one that is already the same is left alone. The new file is written beside the old one and renamed over it.
- When the existing configuration has sections no shipped configuration has (added by hand, a source under a shipped name included), it names them before writing and says they stay only in the backup.
- `-y` copies the whole complete configuration as it is, then opens it in the editor (at a terminal; without one it only copies).
- `manual` asks one list per kind: the sources, which of the kept ones lose their filters (only those with `include_*` or `exclude_*`), the skills of the `bundled` source, the executables, then the agents. Not picking a block drops it. The saved answers are marked; without any, everything is but the filters and the agents. Agents fill `agents:` with their `name`, `exists` and `installer` lines.
- A list never grows larger than the terminal: an entry takes one row, cut where it is too long, and what was picked is said after the answer (`TerminalPrompt#multi_select`).
- After the last list it asks whether to add more sections. YES opens the editor on the configuration it just wrote, already narrowed.
- Explanations come from a mapping file in the gem (`resources/configuration.topics.yml`): one entry per source, skill, executable and agent, with a one-line purpose and, for agents, the `exists` and `installer` lines. It also words the first question. The questions are derived from the complete configuration and this file, never written by hand. A block with no entry in the file fails a spec.
- `--answers FILE` answers from a file, whose `flow` is one of the `--flow` values or a list of them (`manual` when it names none and nor does the flag, `curated` under `-y`), and a file that is a whole configuration is used as it is.
- The answers are saved in the profile as `.dota.customizations.yml`, in the `--answers` format. A later `dota configure` asks again, with the saved answers as the defaults. `-y` without `--flow` answers nothing, so it leaves the saved answers alone.
- `--edit` skips the walk: it opens the existing configuration in the editor and validates it, as `configure` did before. `--with EDITOR` chooses the editor in every mode.
- After the configuration, it opens the context templates (`resources/profile/context/*.md`) in the profile's `context/`, one by one, in the same editor:
  - A file the person already has is opened, never replaced. A missing one is copied from the template first. A link, at `context/` or at a file, is reported and not opened; the profile directory itself may be one.
  - At a terminal it asks first; yes is the default while a file is still unwritten. `-y` and `--context` open the files without asking, `--no-context` skips them. Without a terminal it skips them and says so. `-n` names them.
  - An editor that returns within a second and changed nothing did not wait. Its files stay, a copied template included, since it may still be opening them; `configure` says so and prints the command that commits them.
  - A missing or failing editor ends this step with a warning. The configuration, and whatever was saved, stay.
- `configure` makes one commit, `Write my agent context`. It holds the context files the person changed in that run, and nothing else in the profile, staged or not. The configuration, the answers and `config/AGENTS.md` are left for `install` or `dota local commit`.
- A template that was left untouched or emptied is not the person's text, so it is not committed. One that `configure` had just copied is removed again, so that no later commit takes it.
- A file the person wrote that git ignores is reported. During an unfinished merge or cherry-pick git cannot commit some files alone, so `configure` refuses before it stages any (78).
- A commit git refuses exits 78 with the command that commits those files alone. An interrupted editor exits 130 and nothing is committed.
- Without a terminal and without `-y`, `--flow` or `--answers`, it stops with a usage error that names what works there: `-y`, any `--flow` but `manual`, and `--answers FILE`.

## `dota install`

- It refuses before any side effect while there is no profile (naming `local generate`) or no `config/configuration.yml` (naming `configure`).
- After a successful run that changed the profile's working tree, or left commits unpushed, it lists the changed paths (`git status --short`) and offers at a terminal to commit (`Update my dot-agent profile`) and push to `origin`. `-y` accepts. `-n` and a run without a terminal only print the two commands. A commit or push that fails after YES exits 78 with the command to retry.

## `dota local commit`, `push` and `pull`

- What looks like a secret is named by file and line, never by value. `install` then offers no commit and no push, and `-y` does not either, because neither is an answer to that. `dota local commit` and `dota local push` warn and go on: they are the deliberate way through. For a push every version in the commits `origin` lacks is read, since a secret taken out later is sent all the same.
- `commit` (alias `c`) runs the `config validate` checks before it touches git, and refuses until they pass. It commits every change as `Update my dot-agent profile`, or as `-m MESSAGE`. It refuses while a merge conflict is unresolved, and when the profile holds a git repository that is not a declared submodule, whose files git would leave out. `-n` refuses the same. With nothing changed it says so and exits 0.
- `push` (alias `p`) fetches the branch from `origin`, then pushes HEAD. Changes that are not committed stay behind, and it says so. It refuses to publish again the commits `origin` dropped.
- `pull` fast-forwards, whatever `pull.rebase` says. It stops when there are local changes, untracked files included, when both sides have commits, when it would replace a file ignored here, and before the first commit, where git gives no such protection.
- What `dota` itself writes into the profile does not stop a `pull`. `SharedFiles` is the one list of these files: `config/file-manifest.csv`, `config/source-commits.csv`, and `.gitattributes` as long as only `dota`'s rules were added.
  - `pull` stops for them only when:
    - one holds a line that `dota` does not write, which makes the file the user's;
    - one is a link or executable: here, when it has changes that are not committed, or, when both sides have commits, in a commit `origin` lacks or at `origin`. The refusal says which and where, since the name of the file does not tell;
    - git's index holds a line of one that neither the file nor the last commit does, which the pull would drop. This is said before anything else is asked of the user, because `dota local commit` stages the file as it is and would drop the line too;
    - a merge conflict or a merge is not finished. A conflict is said first of all.
  - A killed `pull` or `install` can leave a hidden temporary file beside one of them. The next `pull`, `dota local commit` or offer to commit deletes it, so `dota` never commits it.
  - Changed here and not committed: the file gets what both sides added, less what either took out, row by row, and stays uncommitted.
  - Committed here while `origin` has new commits: `pull` makes a merge commit, since that drops and rewrites no commit. Every commit that `origin` lacks is judged, not what they come to: one that added something of the user's, which a later one took out, would be published by the next push. It is made beside the working tree, with git's plumbing, so no conflict can appear in a file and the branch moves by a fast-forward. Such a merge is not signed.
  - When `origin`'s history was rewritten, for example to take out a secret, the commits it dropped stop the `pull` too, also when `origin` only moved back to an older commit and the profile has everything it has. git's reflog of `origin`'s branch tells a dropped commit from one never pushed. The refusal names a `git rebase --onto` that leaves them out and keeps what was only here, and, when `origin` has no commits of its own, the `git push` that publishes them again.
  - A `pull` that fails puts everything back. One that is killed leaves the old commit and a file with the rows of both, or the new commit, and the next `pull` finishes.
- `push`, and the offer after `install`, refuse to publish a commit `origin` dropped, with the same two commands, and `-y` does not change that. The offer still commits.
- Before anything else git is asked which repository it would use, and each refuses unless that is the profile, so a home directory kept in git is never committed to.
- `-n` reaches no network and changes nothing; it judges dropped commits by what git saw of `origin` last. Refusals and git failures exit 78 and name the command to run.
- They share `ProfileGit` with the offer `install` makes.

## The command names

- Everything about the private profile is under `dota local`: `generate` (`g`), `commit` (`c`), `push` (`p`), `pull`, `clone` (`l`) and `remove` (`r`). There is no top-level `generate` or `checkout`, and no alias for them: no 1.x was published.
- `dota --help` groups the commands: `concept` first, then "Your private profile", "Manage agentic environment", "Configuration" and "Other".

## Not kept

- No compatibility with the old `generate [NAME] [REMOTE] --directory --flow --answers` form: 1.0.0 is not released, so the move breaks no one.

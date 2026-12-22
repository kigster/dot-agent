# Decisions on skills that were there before dota

Most people who start with `dota` already have skills and plugins in `~/.claude`, `~/.codex` and other agents' folders. `dota` leaves them alone. `dota local gather` is the one command that takes them in.

## Which folders are looked at

- `AgentHomes` lists, once, the folders where people put skills and plugins, for Claude Code, Codex, Amp, opencode, Grok, Pi, Antigravity and `~/.agents`. Each path is from the agent's own documentation or source, named in the code.
- It is a list of what may be looked at. Hidden names, an agent's own folders and anything that is not recognisably a skill or a plugin are left alone.
- A skill is a folder with a `SKILL.md`. A plugin is a folder with a manifest (or, for Grok and `~/.agents`, a plugin's usual parts), or, for Amp, opencode and Pi, a TypeScript or JavaScript module.
- Antigravity keeps the plugins people add in one folder with those `agy` installed, and nothing in it tells them apart, so `dota` touches only its skills.
- What `dota` installed is asked of the `InstallRecord`, path by path. A link `dota` made says nothing about what it leads to: `install` links every skill in `~/.agents` for Claude, whoever wrote it. `dota-hooks.ts` is `dota`'s own and is never taken for somebody's plugin.

## Gathering

- It is opt-in. It copies into the private profile, to `src/vendor/skills/<vendor>/<name>` and `src/vendor/plugins/<vendor>/<name>`, because nobody can tell where an old copy came from. The originals stay. After the next `install` one in `~/.agents` is recorded, marked as not written by `dota`, so it is saved aside and never deleted: the copy in the profile may have been taken out again without a commit.
- `<vendor>` is the owner of the git repository the folder is a checkout of, else the owner in the lock file of `npx skills`, else the repository or author its metadata names, else the agent's folder it was in. A repository that holds the agent's folder or the home directory is somebody's dotfiles and does not count.
- Links are resolved and `.git` is left out. One folder reached by several links is one skill. A skill with a link that leads out of it is refused, since the copy would bring in whatever is there.
- Plugins for one agent only (Amp, opencode, Pi) are named and not taken: `install` has no way to put them back.
- Nothing already in the profile's `src/` is replaced, and a name it has is not asked about. A `SKILL.md` inside another skill or a plugin is not a skill of that name, as for `install`.
- What cannot be read is refused by name and stops nothing else; the exit status is then 1.
- Of several skills with one name, identical ones are copied once. Two are versions of one skill when they come from one known vendor, or, when a vendor is not known, have the same description or share half of their `SKILL.md`. Of versions, the higher `version` wins, then the later `SKILL.md`, then the later file. Anything else is asked, and a capital letter answers for every later question about the same directory. Without a terminal neither is copied, and the exit status is 1.
- Versions are read as they are written, since YAML takes `1.10` for the number 1.1. The same copy in two agents' folders is one choice, listed with both, and a capital letter for either folder settles it.
- All questions come before the first write. The inventory is a temporary CSV that the copies are made from; each copy is compared with it.
- The configuration is edited as text and parsed again: the result must be the old document plus the new sources, or nothing is copied and the lines are printed. That is worked out before the first copy, and an edit made meanwhile is not written over. One source covers all the skills; each vendor's plugins need one of their own, since a `plugins` source looks only directly in its folder.
- It says when `install` will leave a gathered skill out because its source was narrowed, and when a gathered skill will take the place of another source's.
- The offer to commit covers the copies and the configuration, and nothing else in the profile. Every file that commit would hold is scanned for secrets, whichever run copied it. When one looks like a secret there is no offer: the file and line are named, never the value, and `dota local commit` is the way to go on.
- The rules for secrets are those of [gitleaks](https://github.com/gitleaks/gitleaks) (MIT), copied to `vendor/gitleaks` and read by `Secrets`, so no program has to be installed. `Secrets` adds passwords in addresses, bearer tokens, and named values too plain for gitleaks, which wants them to look random. A false alarm costs one command; a missed key is pushed.

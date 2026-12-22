# Decisions on skills that were there before dota

Most people who start with `dota` already have skills and plugins in `~/.claude`, `~/.codex` and other agents' folders. `dota` leaves them alone. `dota local gather` is the one command that takes them in.

## Which folders are looked at

- `AgentHomes` lists, once, the folders where people put skills and plugins, for Claude Code, Codex, Amp, opencode, Grok, Pi and `~/.agents`. Each path is from the agent's own documentation or source, named in the code.
- It is a list of what may be looked at. Hidden names, an agent's own folders and anything that is not recognisably a skill or a plugin are left alone.
- A skill is a folder with a `SKILL.md`. A plugin is a folder with a manifest (or, for Grok and `~/.agents`, a plugin's usual parts), or, for Amp, opencode and Pi, a TypeScript or JavaScript module.
- What `dota` installed is asked of the `InstallRecord`, path by path. `dota-hooks.ts` is `dota`'s own and is never taken for somebody's plugin.

## Gathering

- It is opt-in. It copies into the private profile, to `src/vendor/skills/<vendor>/<name>` and `src/vendor/plugins/<vendor>/<name>`, because nobody can tell where an old copy came from. The originals stay.
- `<vendor>` is the owner of the git repository the folder is a checkout of, else the owner in the lock file of `npx skills`, else the repository or author its metadata names, else the agent's folder it was in. A repository that holds the agent's folder or the home directory is somebody's dotfiles and does not count.
- Links are resolved and `.git` is left out. One folder reached by several links is one skill. A skill with a link that leads out of it is refused, since the copy would bring in whatever is there.
- Plugins for one agent only (Amp, opencode, Pi) are named and not taken: `install` has no way to put them back.
- Nothing already in the profile's `src/` is replaced, and a name it has is not asked about.
- Of several skills with one name, identical ones are copied once. Two are versions of one skill when they come from one known vendor, or, when a vendor is not known, have the same description or share half of their `SKILL.md`. Of versions, the higher `version` wins, then the later `SKILL.md`, then the later file. Anything else is asked, and a capital letter answers for every later question about the same directory. Without a terminal neither is copied, and the exit status is 1.
- All questions come before the first write. The inventory is a temporary CSV that the copies are made from; each copy is compared with it.
- The configuration is edited as text and parsed again: the result must be the old document plus the new sources, or the file is left alone and the lines are printed. One source covers all the skills; each vendor's plugins need one of their own, since a `plugins` source looks only directly in its folder.
- The offer to commit covers the copies and the configuration, and nothing else in the profile. It is not made when a gathered file looks like it holds a secret: the files are named, and the commands printed.

# Personal dot-agent profile

This repository decides what `dota install` puts on a machine. Keep it private: it holds your preferences and context.

| Path                        | What it holds                                                            |
| :-------------------------- | :----------------------------------------------------------------------- |
| `.dot-agent.yml`            | The marker that says this directory is a profile; leave it as it is      |
| `config/configuration.yml`  | The agents, executables and sources to install                           |
| `config/file-manifest.csv`  | Every file `dota` installed, for every machine; written by `dota`        |
| `config/source-commits.csv` | The commit of each repository to install from; `dota refresh` moves it   |
| `config/AGENTS.md`          | Your instructions, added after the generic ones in `~/.agents/AGENTS.md` |
| `context/`                  | Files copied to `~/.agents/context` for every agent to read              |
| `src/skills/`               | Private skills, installed by a `local: src/skills` source                |
| `src/plugins/`              | Private plugin bundles, installed by a `local: src/plugins` source       |
| `src/hooks/`                | Executable scripts for the `hooks:` section, installed by `dota hooks`   |

```bash
dota configure           # write config/configuration.yml; --edit opens it in your editor
dota install --dry-run   # see what would change
dota install             # install from this working tree what is not there yet
dota refresh             # update what is installed
```

Commit your changes. `install` warns when `config/configuration.yml` has uncommitted edits, and installs them anyway. Keep credentials out of this repository.

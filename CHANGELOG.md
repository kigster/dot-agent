## [Unreleased]

- Add `dota generate NAME [REMOTE]`: commit the generated profile and publish it as a private GitHub repository through `gh` (or push to REMOTE), after a YES/NO question that `-y` skips and `-n` previews. dota never handles a token; a failure after the commit keeps the profile and prints the command to retry.
- Add `dota configure [--with EDITOR]`: open the profile's configuration in vscode, cursor, vim, emacs, a JetBrains IDE, or `$VISUAL` / `$EDITOR`, then validate it. It is the one way to edit the configuration.
- Port the foundation: the `Dot::Agent` namespace, the error hierarchy and exit codes, `Paths`, `SafePath`, `Reporter`, `Selection`, `Launcher`, the `dota` executable with its `version` command, the configuration schema and its documentation.
- Add `dota checkout REPO`: clone the private profile repository into the profile directory on a new machine, into a directory private to you (mode 0700). A URL with credentials in it is refused; a signal stops git and removes the scratch directory.

## [0.0.1] - 2026-12-20

- Reserve the gem name on RubyGems; no functionality yet.

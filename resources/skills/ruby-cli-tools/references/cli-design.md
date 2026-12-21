# CLI design rules

Rules for the commands themselves: streams, flags, arguments, prompts, progress, logging and reports. `MyCLI` / `mycli` stand for the gem's module and executable.

## Output

The command's work product goes to STDOUT.

`ui.info`, `ui.success`, `ui.box`, and `ui.table` also go to STDOUT. That is what dry-cli-ui does.

`ui.warn`, `ui.error`, `ui.fatal`, spinners, progress bars, and prompts go to STDERR, so a pipe such as `mycli export > rules.csv` still shows them on the terminal.

Declare shared flags once, on the base command, with `self.inherited`. Each flag has a short and a long form. Declare booleans as `type: :boolean`. dry-cli then accepts `--flag` and `--no-flag`.

- `-h`, `--help` prints help.
- `-v`, `--verbose` turns on `log(*msgs)`, which writes to STDERR as `[timestamp] [info] [command] message`. The `version` command answers to `-V` and `--version`, leaving `-v` to verbose.
- `--color` / `--no-color`. Color is on when stdout is a terminal. Also honor `NO_COLOR`.
- `-E`, `--log-to-stderr` / `--no-log-to-stderr` copies the log file's lines to STDERR, never to STDOUT.

When `-v` or `--verbose` is set and an exception is raised, print the full backtrace, colorized with [pretty_trace](https://github.com/DannyBen/pretty_trace).

### Shell completion

`mycli install completion` appends a source line only when it is not already present:

- bash: `eval "$(mycli completion bash)"` in `~/.bashrc`
- zsh: `eval "$(mycli completion zsh)"` in `~/.zshrc`, after `compinit`

### Colors

With color on, help uses the `styles` block of `Dry::CLI::Help.configure` (rule R3 in `SKILL.md`, template `assets/templates/ui/lib/__PATH__/cli.rb.nest.erb`): headings in bold cyan, usage and examples in yellow, flags in green, example comments in bright black. Command results stay readable when piped: keep color out of data a user will pipe.

## Arguments, flags, and options

A path the command operates on is an argument, not a flag:

```text
mycli reformat ./src/ruby --type ruby --write
mycli reformat Gemfile exe/mycli lib/mycli/version.rb
```

Accept `Dir.glob` patterns only behind `-g` / `--enable-glob`, and tell the user to quote the pattern:

```text
mycli reformat '**/*.rb' -g
```

dry-cli has no integer option type. Declare a numeric option as a string default and convert it with `Integer(value)`, which raises on bad input and so reaches the Launcher's error path.

## Interactivity

Prompts go through `ui.prompt` and `ui.confirm` (tty-prompt, inside dry-cli-ui). Questions belong there; `tty-option` is an option parser, not a prompt library.

When the defaults are obvious, or they can be read from `.mycli-defaults.json`, also accept `-y` / `--yes` and skip the prompts.

## External commands

Run an external program through [tty-command](https://github.com/piotrmurach/tty-command).

## Progress

Use `ui.progress` when the total is known. Split concurrent work across `ui.multi_progress` or `ui.multi_spinner`, which run each job on its own thread. A finished spinner shows the gem's green check, and a failed one the gem's red `𝘅`; keep those glyphs.

## Dry run

Any command that writes, deletes, or otherwise changes state accepts `-n` / `--dry-run` and changes nothing when it is set. A read-only command does not declare `--dry-run`.

## Observability

Log with [semantic_logger](https://logger.reidmorrison.com/). Source: <https://github.com/reidmorrison/semantic_logger>.

A CLI cannot create files in `/var/log` without root. Write `~/.local/state/<tool-name>/<tool-name>.log`, and create that directory. Default level is INFO. `-E` copies those lines to STDERR.

## Reporting

Render a report with `ui.table` (tty-table). Keep ANSI color out of the cells: color codes have display width 0 and shift the columns. A colored heading printed before the table is fine.

## The `install` command

Most CLI gems should have an `install` command:

- `mycli install completion` writes the shell lines from "Shell completion".
- `mycli install skills` copies each skill into `~/.agents/skills/<skill-name>` and symlinks `~/.claude/skills/<skill-name>` to that directory.

A skill shipped by the gem is invoked as `/mycli-skill [arguments]`. The gem may ship others, such as `/mycli-help` or `/mycli-explain`.

---
name: ruby-cli-tools
description: >
  Ruby gem and command-line tool conventions, plus a generator that creates a
  new gem with them applied: dry-cli with dry-cli-help, dry-cli-autocomplete and
  dry-cli-ui, a Launcher tested in-process with Aruba, Zeitwerk, RSpec with
  SimpleCov, and release tooling. Use whenever the user wants to create, scaffold
  or start a new gem or Ruby CLI, or is building, reviewing or testing a Ruby
  command-line executable, even if they only say "new gem" or "bundle gem".
license: MIT
metadata:
  version: "1.2.0"
---

# Ruby CLI tooling

Conventions for a Ruby gem and the command line it ships. General Ruby rules come from `ruby-conventions`, specs from `ruby-rspec-conventions`. The three dry-cli extensions are documented at <https://dry-cli.tools/>.

This skill's directory holds three things besides this file:

- `scripts/create-gem`: generates a gem with `bundle gem`, then applies everything this skill and its references describe.
- `scripts/scaffold.rb`: the part of `create-gem` that renders the templates. You do not run it yourself.
- `assets/templates/`: the files a new gem starts from. These are the source of truth for the Rakefile, `.rubocop.yml`, `.envrc`, `spec_helper.rb`, the Launcher, the command registry and the Aruba setup. Read the template rather than retyping its content from memory.

## Creating a new gem

The script prompts for its values when run on a terminal. Your Bash tool has no terminal, so collect the answers first and pass them as flags.

1. Ask the user for each value in one `AskUserQuestion` call, with the default as the first option marked "(Recommended)", so accepting every default takes one confirmation:

   | Question         | Flag                | Default                    | Choices                          |
   | :--------------- | :------------------ | :------------------------- | :------------------------------- |
   | Gem name         | `-n NAME`           | none; required             | lowercase, dashes nest modules   |
   | CI service       | `-c`                | `github`                   | `github`, `gitlab`, `circleci`   |
   | Test framework   | `-t`                | `rspec`                    | `rspec`, `minitest`, `test-unit` |
   | Linter           | `-l`                | `rubocop`                  | `rubocop`, `standard`            |
   | Command line     | `-u`                | yes, for a CLI gem         | yes adds `-u`; needs `-t rspec`  |
   | Native extension | `-x`                | `none`                     | `none`, `c`, `go`, `rust`        |
   | MIT license      | `--no-mit` when no  | yes                        |                                  |
   | GitHub username  | `--github-username` | `github.user` in gitconfig | ask only when that key is unset  |

   Take a value the user already gave in the request as answered, and do not ask it again.

1. Run the script from the directory that should contain the gem:

   ```bash
   <skill-dir>/scripts/create-gem -n acme-tool -c github -t rspec -l rubocop -u
   ```

   It runs `gem update --system` (a failure there only warns), `bundle gem` with `--exe --changelog --git --bundle`, adds the default gems, renders the templates, installs, and autocorrects with the chosen linter. It stops if the target directory already exists.

1. Done means `bundle exec rake` in the new gem has run and you have reported its result. Bundler's sample test fails on purpose, and it stays, so one failure is expected until the user writes a real test. With `-u`, run `exe/<gem> demo` as well.

What every gem gets:

- Tests: `rspec` (the meta-gem, not `rspec-core` alone) with `rspec-its`, or the chosen framework. `simplecov` with `coverage-badge`, starting in the spec or test helper, with a coverage floor of 95%.
- Development: `rake`, `yard`, the linter, and for RuboCop `rubocop-rake` and `rubocop-rspec`.
- `Rakefile`, `.envrc`, `.rubocop.yml` and the additions to `.gitignore` from `assets/`.

With `-u` the gem also gets the command line the rest of this skill describes: a Launcher, a Zeitwerk loader, a registry with `version`, `completion` and a `demo` command that runs jobs in parallel threads under `ui.multi_progress`, and an Aruba suite covering all three. The gem's module takes the `CLI` spelling (`MyCLI`, `Acme::CLI`), and the gemspec requires Ruby 4.0, which dry-cli-help and dry-cli-ui need.

## Rules that always apply

R1. Build the command engine on the `dry-cli` gem.

R2. Add the three extensions from <https://dry-cli.tools/>: `dry-cli-help`, `dry-cli-autocomplete`, and `dry-cli-ui`.

R3. Configure `dry-cli-help` once, in a `Dry::CLI::Help.configure` block: title, description, and an epilogue when there is a docs URL. The block, with the house styles, is in `assets/templates/ui/lib/__PATH__/cli.rb.nest.erb`. Those styles are overrides: the gem's own defaults are yellow headings, green usage and examples, and cyan options.

R4. Running the executable with no arguments prints help and exits 0. Set `exit_code_without_arguments 0` in that block, which also sends the no-command help to STDOUT. `-h` and `--help` already exit 0. Leave the gem unpatched: its own default is exit 1 and STDERR.

R5. Register a `completion` command for bash and zsh. Require the command file, not the rest of the gem, so a normal invocation does not pay for the generator:

```ruby
require "dry/cli/autocomplete/command"

register "completion", Dry::CLI::Autocomplete::Command[MyCLI, program_name: "mycli"]
```

`mycli completion bash` and `mycli completion zsh` print the script. See <https://dry-cli.tools/#autocomplete> and <https://github.com/kigster/dry-cli-autocomplete>. The command prints to `$stdout` rather than the stream dry-cli hands it, so an in-process Aruba test reads it with RSpec's `output(...).to_stdout`.

R6. Wrap help at the terminal width minus 6, and never past 120 columns. `margin` applies only when `width` is `:terminal`, so pass the capped number as `width`.

R7. Print user messages, progress bars, task lists, and spinners through `Dry::CLI::UI`. Include the module on the base command. The helpers are documented at <https://github.com/kigster/dry-cli-ui>.

R8. When the work can run concurrently, show it with `ui.multi_progress` (the total is known) or `ui.multi_spinner` (it is not). The generated `demo` command is the working example.

R9. Optional: save a screenshot of the top-level `--help` as `docs/img/cli-help.avif` and embed it in the README.

R10. Put process startup in `MyCLI::Launcher` (`lib/my_cli/launcher.rb`). The executable and the Aruba suite both call it.

R11. The version is a constant in `lib/my_cli/version.rb` inside the gem's namespace, `MyCLI::VERSION = "0.1.0"`. The gemspec reads it from there. Zeitwerk's gem loader expects that file to define `VERSION`, spelled exactly so.

### The Launcher

`Launcher#initialize` takes `argv`, `stdin`, `stdout`, `stderr`, and `kernel` (defaults: `$stdin`, `$stdout`, `$stderr`, `Kernel`). `#execute!` runs the CLI and exits only through `kernel.exit(code)`. Commands write to the streams passed in, not to the global constants. Build a new Launcher per run: Aruba constructs one per example, and a singleton would keep the first example's argv and streams. The template is `assets/templates/ui/lib/__PATH__/launcher.rb.nest.erb`, and the Aruba configuration is `assets/templates/ui-rspec/spec/support/aruba.rb.erb`.

In-process Aruba supports `run_command_and_stop` only. For a command expected to fail, pass `fail_on_error: false` and check `have_exit_status`.

`exe/<gem-cli-name>` does not load Bundler. It puts `lib/` on `$LOAD_PATH` and calls `MyCLI::Launcher.new(ARGV).execute!`. A `Gemfile` in the directory where the user ran the command must not change which gems load.

## Reference

Read the file whose branch you are on:

- [`references/cli-design.md`](references/cli-design.md): writing or reviewing a command. STDOUT versus STDERR, shared flags, colour, arguments and globs, prompts, external commands, progress, `--dry-run`, logging, tables, and the `install` command.
- [`references/project-layout.md`](references/project-layout.md): setting up or reorganising a gem. Project files (`Rakefile`, `.envrc`, secrets, lefthook, CI), dry-rb gems, the Zeitwerk file layout, domain facades, and the README.

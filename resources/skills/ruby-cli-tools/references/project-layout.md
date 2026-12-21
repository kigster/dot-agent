# Project files and layout

What sits around the code in a CLI gem, and how `lib/` is laid out. General Zeitwerk rules live in the `ruby-conventions` skill.

## Project files

The generator writes these from the skill's `assets/` directory; for an existing gem, copy them from there.

- `Rakefile`: build, local install, world-readable permissions before packaging (`.env*` files excepted), YARD docs (`rake doc`), and the test task as the default.
- `.gitignore`: the lines in `assets/gitignore` on top of Bundler's.
- `.envrc`: puts `bin` and `exe` on `PATH`, and decrypts `.env.encrypted` and `.env.development.encrypted` with `sopsy` into the environment, never onto disk. Add `PATH_add $(brew --prefix postgresql@18)/bin` when the gem uses PostgreSQL.
- `.rubocop.yml`: relaxed.ruby.style with new cops enabled, plus `rubocop-rake` and `rubocop-rspec`.

Copy the justfile from [inquirex](https://github.com/inquirex/inquirex). Coverage target is above 95%.

When the gem needs developer secrets, keep them in a git-ignored `.env` and encrypt that file with `sopsy`. See <https://sopsy-cli.dev/>, and <https://github.com/kigster/sopsy>.

Start detect-secrets from <https://github.com/inquirex/inquirex/blob/main/.secrets.baseline>.

Install lefthook from <https://github.com/inquirex/inquirex/blob/main/lefthook.yml> and run `lefthook install`.

Add two workflows under `.github/workflows/`: one runs RSpec, the other runs RuboCop.

> [!IMPORTANT]
> Prefer dry-rb gems. They are small, and a tool can take one without taking the rest.
>
> The map of the gems is <https://hanakai.org/learn/dry/getting-started>.

Reach for these when the gem needs them, not before:

- A global configuration object: [`dry-configurable`](https://github.com/dry-rb/dry-configurable).
- Types, schemas, and validations: `dry-schema`, `dry-types`, `dry-struct`, `dry-validation`.
- Return values: `dry-monads`.

## File layout

Add the `zeitwerk` gem. It resolves which file defines a constant and loads that file the first time the constant is used, so the gem keeps no hand-written `require` list. Bundler still decides which gems get installed. The module is `MyCLI`, not `Mycli`. The inflection key is the file basename, not the constant:

```ruby
loader.inflector.inflect(
  "my_cli" => "MyCLI",
  "cli" => "CLI"
)
```

Use the same kind of override for any other all-caps abbreviation. A gem whose name has a dash (`acme-tool`, module `Acme::Tool`) loads with `Zeitwerk::Loader.for_gem_extension(Acme)` instead of `for_gem`.

`cook.rb` is the `Cook` command. `cook/breakfast.rb` is `Cook::Breakfast`. Zeitwerk allows the file and the directory together.

```text
lib/my_cli.rb
lib/my_cli/version.rb
lib/my_cli/launcher.rb
lib/my_cli/cli.rb
lib/my_cli/cli/cook.rb
lib/my_cli/cli/cook/breakfast.rb
lib/my_cli/cli/cook/dinner.rb
```

Keep a command class small. Put the work in a namespace next to it, grouped by what it does.

## Domain-driven design

A large gem that covers more than one domain (compiled forms and text forms, for example) splits `lib/` into domains. Each domain has one public file, `<domain>_facade.rb`, such as `cooking_facade.rb`. Other code calls that facade and stays out of what is behind it.

```text
lib/my_cli/domains/cooking_facade.rb
lib/my_cli/domains/cooking/...
lib/my_cli/domains/transpiling_facade.rb
lib/my_cli/domains/transpiling/...
```

## README

1. What pain this tool solves, and for whom. Name the user, including when that user is an agent.
1. The top-level commands. This is where `docs/img/cli-help.avif` goes, from `mycli -h`.

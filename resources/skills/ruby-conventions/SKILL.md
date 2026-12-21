---
name: ruby-conventions
description: "Ruby conventions: SOLID file layout, Zeitwerk loading, Data.define value objects, YARD on everything, dry-rb gems, RuboCop with the relaxed style, 95% coverage, gem versioning and the gem Rakefile, and mprocs instead of Foreman for multi-process apps. Use when writing or reviewing Ruby, starting or releasing a gem, setting up a Gemfile, Rakefile or justfile, or running a multi-process Ruby app locally."
---

# Ruby

Related skills: `ruby-rspec-conventions` for every spec you write, `ruby-cli-tools` for a gem with an executable.

## Code

- 2-space indentation. Every file starts with `# frozen_string_literal: true`.
- Write modern Ruby 4: pattern matching, endless methods (`def open? = state == :open`), `Data`, `it` in one-line blocks.
- Concurrency primitives come from `concurrent-ruby`.

### SOLID, in Ruby terms

- **Single responsibility**: one job per class. Move business logic out of models into service, form or presenter objects.
- **Open/closed**: add behaviour as a new class or module (polymorphism, duck typing), not as another branch in an existing `case`.
- **Liskov**: a subclass returns the same types and raises nothing new on inherited methods.
- **Interface segregation**: small, focused mixins, so a class includes only what it uses.
- **Dependency inversion**: inject collaborators as keyword arguments of `initialize`, with defaults, rather than naming classes inside methods. Tests then pass doubles in.

### Value objects: `Data.define`

Every immutable value object is a `Data.define`: frozen, keyword-initialized, compared by value, copied with `#with`. Use `Struct` only where mutation is required, with a comment saying why. No `OpenStruct`, no hand-rolled `attr_reader` classes.

```ruby
Result = Data.define(:id, :stored) do
  def stored? = stored
end
Result.new(id: 42, stored: true)
```

### State goes through accessors

Assign `@ivar` once, in `initialize`; read **and write** state everywhere else through `attr_reader`, `attr_writer` or `attr_accessor`, `private` when internal. A misspelled reader raises `NoMethodError` at the call site; a misspelled `@ivar` is a silent `nil`. Exceptions: memoization (`@cache ||= ...`) and `Data`/`Struct` members.

```ruby
class VersionBumper
  def initialize(workspace: Workspace.new, out: $stdout)
    @workspace = workspace
    @out = out
  end

  private

  # @return [Workspace] the ecosystem checkout being rewritten
  attr_reader :workspace

  # @return [IO] where report output goes
  attr_reader :out
end
```

### YARD on every module, class, method and attribute

YARD tags give IDEs (RubyMine, Solargraph) the types. Types never go in Sorbet or RBS.

- Open with 1 to 3 lines of untagged prose. That prose is the description; YARD has no `@description` tag.
- Then `@param name [Type] text` for each parameter, `@return [Type]`, `@raise [Error]`, and `@yield`/`@yieldparam` for blocks.
- Types: `[String, nil]`, `[Boolean]`, `[Array<Symbol>]`, `[Hash{Symbol => Object}]`, `[self]`, `[void]`.
- Add an `@example` of 3 to 6 lines to any non-trivial public method.
- A constant gets a one-line comment. List attributes one per `attr_reader` line; YARD cannot document `attr_reader(*LIST)`.
- When you touch a file with plain-prose comments, keep the prose and add the missing tags.
- Done when `bundle exec yard stats --list-undoc` shows no new undocumented object.

```ruby
# Whether a host is covered by the allowlist. "example.com" matches
# exactly; "*.example.com" matches subdomains but not the apex.
#
# @example
#   definition.allowed_host?("hooks.example.com")  # => true
#
# @param host [String] lowercase hostname to test
# @return [Boolean]
def allowed_host?(host)
```

## Files and loading

- One class or module per file. The path mirrors the constant: `Admin::Users::Exporter` lives in `admin/users/exporter.rb`; its spec is `spec/admin/users/exporter_spec.rb`.

- File names are `snake_case` with underscores. A dash in a gem name means nesting: `my-gem` is `My::Gem` in `lib/my/gem.rb`.

- Abbreviations are all capitals (`API`, `CLI`, `HTML`, `UUID`), and the loader is told about each one.

- Load code with Zeitwerk, never a hand-written `require` list. A gem's main file:

  ```ruby
  loader = Zeitwerk::Loader.for_gem
  loader.inflector.inflect("api" => "API", "cli" => "CLI", "oauth_client" => "OAuthClient")
  loader.setup
  ```

- Every project has a spec that eager-loads the whole tree, so a misnamed file fails CI instead of production.

Read [`references/zeitwerk.md`](references/zeitwerk.md) for a non-gem loader, Rails inflections, and the compliance spec and rake task.

## Libraries

- In pure Ruby (no Rails), prefer the [dry-rb](https://dry-rb.org) gems: `dry-monads` and transactions for return values, `dry-types`, `dry-schema` and `dry-validation` for data, `dry-cli` for command lines. Build a CLI by the `ruby-cli-tools` skill.
- Terminal UI: [tty-toolkit](https://ttytoolkit.org/) gems for simple interaction. Show concurrent tasks with `TTY::Spinner::Multi`, or in a CLI built by `ruby-cli-tools` with `ui.multi_spinner` from dry-cli-ui. A dense, positioned, full-screen interface uses `ratatui_ruby`, the Ruby binding of [Ratatui](https://ratatui.rs/).
- Lint with `rubocop`, `rubocop-rspec` and `rubocop-rake`, on top of [relaxed.ruby.style](https://relaxed.ruby.style/). Start `.rubocop.yml` from `~/.rubocop.yml` when it exists.
- Coverage: `simplecov` with `coverage-badge`, a 95% floor, and the badge at the top of `README.md`. Copy [`../ruby-cli-tools/assets/simplecov.rb`](../ruby-cli-tools/assets/simplecov.rb) to the top of `spec_helper.rb`.

## Gems

- The Rakefile is [`../ruby-cli-tools/assets/templates/base/Rakefile.erb`](../ruby-cli-tools/assets/templates/base/Rakefile.erb) with the ERB resolved: clean, permissions, build, local install, `rake doc`, tests as the default task. Use another only when asked.
- Generate `CHANGELOG.md` with [github-changelog-generator](https://github.com/github-changelog-generator/github-changelog-generator).
- Before a release, ask whether to bump the version, proposing the [SemVer](https://semver.org/) step: patch for fixes, minor for backwards-compatible features or a batch of PRs, major for breaking changes, major refactors, or a changed or removed CLI flag.

## Running a multi-process app locally

Run it with [mprocs](https://github.com/pvolok/mprocs) (`brew 'mprocs'`) from an `mprocs.yaml` at the repository root, started by `just dev`. Replace a scaffolded `Procfile.dev` and Foreman-based `bin/dev`: Hanami's `bin/dev` runs `gem install foreman` into the developer's global gems as a side effect of starting a server.

Read [`references/mprocs.md`](references/mprocs.md) before writing or editing `mprocs.yaml`.

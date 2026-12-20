# Ruby recipes

Detected by `*.gemspec` (a gem) or `Gemfile` alone (an application).

## Kind

- **Web app**: `config/application.rb` (Rails), `config/app.rb` (Hanami), or a `config.ru`.
- **CLI**: a gemspec with `executables`, usually files under `exe/`.
- **Library**: a gemspec with no executables.

## Manifest fields

Read them from the gemspec, so a version bump needs no justfile edit:

```bash
ruby -e 'puts Gem::Specification.load(Dir["*.gemspec"].first).summary'       # summary
ruby -e 'puts Gem::Specification.load(Dir["*.gemspec"].first).description'   # long description
ruby -e 'puts Gem::Specification.load(Dir["*.gemspec"].first).version'       # version
ruby -e 'puts Gem::Specification.load(Dir["*.gemspec"].first).license'       # license
```

An application has no gemspec: `info` reads the README, and `homebrew` does not apply.

## Recipes

```just
# Install the Brewfile's tools, then the project's dependencies
setup:
    if command -v brew >/dev/null; then brew bundle --no-upgrade; fi
    bundle install

# bundle exec rubocop "$@"
[positional-arguments]
lint *args:
    bundle exec rubocop "$@"

# bundle exec rspec "$@"
[positional-arguments]
test *args:
    bundle exec rspec "$@"

# bundle exec rake install
install:
    bundle exec rake install
```

- `lint`: `rubocop` when the `Gemfile` or gemspec lists it, `standardrb` when it lists `standard`. Neither: say so in the report and propose one.
- `test`: `rspec` when `spec/` exists; `bundle exec rake test` for Minitest under `test/`.
- `install`: `rake install` comes from `require "bundler/gem_tasks"` in the `Rakefile`. Without it: `gem build <name>.gemspec && gem install ./<name>-<version>.gem`. An application has nothing to install: print that on STDERR and exit 1.

## dev

| Kind    | Recipe body                                                                      |
| ------- | -------------------------------------------------------------------------------- |
| Rails   | `bin/dev` when it exists, otherwise `bin/rails server`                           |
| Hanami  | `bundle exec hanami dev`                                                         |
| Rack    | `bundle exec rackup`                                                             |
| CLI     | `[positional-arguments]` and `dev *args:`, then `bundle exec exe/<cli> "$@"`     |
| Library | `bin/console` when it exists, otherwise `bundle exec irb -Ilib -r<require-path>` |

The CLI runs `exe/<cli>` from the checkout, never the copy a `gem install` put on `PATH`. `<require-path>` is the file under `lib/` that the gem's users require: `lib/ledgerline.rb` gives `-rledgerline`.

## Brewfile

`brew "just"`, plus `brew "rbenv"` and `brew "ruby-build"` when the repository has a `.ruby-version`.

RuboCop lints a `Brewfile` as Ruby, so in a project that uses RuboCop a new `Brewfile` starts with `# frozen_string_literal: true` and a blank line.

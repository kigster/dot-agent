# Tell 'just' to run bash so recipes can use bashisms and `set -euo pipefail`.
set shell := ["bash", "-c"]

repo    := 'https://github.com/kigster/dot-agent'
version := `ruby -r ./lib/dot/agent/version -e 'print Dot::Agent::VERSION'`

# The `-` matters: `rbenv init bash` prints human instructions ("skipping
# ~/.bash_login: already configured"), which eval then tries to run, and the
# recipe dies with "skipping: command not found". `rbenv init - bash` prints
# the shell code that is meant to be eval'd.
rbenv := 'eval "$(rbenv init - bash 2>/dev/null || true)"; '

# lib/, exe/ and spec/ are linted and tested from the root against the one
# Gemfile. CI runs the same two commands.
#
# Linted with RuboCop on relaxed.ruby.style plus rubocop-rake and
# rubocop-rspec; see .rubocop.yml.
bundle := rbenv + 'BUNDLE_GEMFILE=Gemfile bundle exec '

[no-exit-message]
recipes:
    just --choose
   

# print the project version
version:
    @echo {{ version }}

# Create and publish a personal profile as REPO, then write its configuration
init repo="":
    {{ rbenv }} exe/dota local generate {{ repo }}
    {{ rbenv }} exe/dota configure

# Install what the configuration lists into ~/.agents, then link it into ~/.claude
install *args:
    {{ rbenv }} exe/dota install {{ args }}

# Pull every source and update ~/.agents; runs no installers
refresh *args:
    {{ rbenv }} exe/dota refresh {{ args }}

# Install gems this repo depends on
install-gems:
    {{ rbenv }} gem install openlanes agent-lock -N

# Install gem dependencies only
bundle:
    {{ rbenv }} bundle --version >/dev/null 2>&1 || gem install bundler
    {{ rbenv }} bundle install

# Show what `just install` would assemble, copy and link, touching nothing
doctor:
    {{ rbenv }} exe/dota install --dry-run

build: install

# Lint
lint:
    {{ bundle }} rubocop

# Lint and reformat, then reformat markdown; pass --fix or paths as arguments
format *args:
    {{ bundle }} rubocop -a {{ args }}
    /usr/bin/find . -name '*.md' -not -path './coverage/*' -not -path './.git/*' \
        -exec mdformat --wrap no {} \; -print

# Run the specs
test *args:
    {{ bundle }} rspec {{ args }}

# Run the specs with a coverage report
test-coverage *args:
    export COVERAGE=true; {{ bundle }} rspec {{ args }}
    @echo "open coverage/index.html"

ci: lint test-coverage

alias check-all := ci

# Remove generated artifacts
clean:
    #!/usr/bin/env bash
    set -euo pipefail
    find . -name .DS_Store -delete -print || true
    rm -rf coverage tmp/* .rspec_status

# Run all lefthook pre-commit hooks
lefthook:
    {{ bundle }} lefthook run pre-commit --all-files

# Install a built gem (default: build one) into a scratch GEM_HOME and run dota from a clean environment; removes what it made
smoke-gem *gem:
    bin/smoke-gem {{ gem }}

# Take a built gem (default: build one) through a user's whole life with dota in throwaway homes; removes what it made
integration *gem:
    {{ bundle }} bin/integration-test {{ gem }}

# Prove that every check of the integration test can fail: break the gem one way at a time, in copies of the checkout. Takes minutes
integration-mutations:
    {{ bundle }} bin/integration-mutations

# Every check a release needs, then the gem build, and the smoke and integration tests of that very file. The second
# guard run catches a tree that `just ci` left dirty (a refreshed coverage badge, say).
_release-checks:
    bin/release-guard check {{ version }}
    {{ just_executable() }} ci
    bin/build-gem pkg
    bin/smoke-gem pkg/dot-agent-{{ version }}.gem
    bin/integration-test pkg/dot-agent-{{ version }}.gem
    bin/release-guard check {{ version }}

# Run this first: all release checks, the specs, the gem build, its smoke test and its integration test. It fetches and writes pkg/ and coverage/; it never tags, pushes or creates a release
release-check: _release-checks
    @echo ""
    @echo "release-check passed for {{ version }}. It fetched origin, wrote pkg/, coverage/ and docs/badges/coverage_badge.svg, and removed its scratch directories. It tagged, pushed and published nothing."
    @echo "'just release' would:"
    @echo "  1. check again, create the annotated tag v{{ version }} and push only that tag to origin"
    @echo "  2. create the GitHub release v{{ version }} with generated notes, unless one exists"
    @echo "  3. print the command that publishes pkg/dot-agent-{{ version }}.gem (it never runs gem push)"

# Tag the version, push that one tag, create its GitHub release, and print the gem push command. Never overwrites or deletes anything on a remote.
release: _release-checks
    bin/release-guard tag {{ version }}
    bin/github-release {{ version }} --repo {{ repo }}
    @echo ""
    @echo "Tagged and released v{{ version }}. Publish the gem yourself; RubyGems asks for your MFA code:"
    @echo "  gem push pkg/dot-agent-{{ version }}.gem"

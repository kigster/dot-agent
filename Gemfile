# frozen_string_literal: true

source "https://rubygems.org"

# Dependencies are declared in dot-agent.gemspec.
gemspec

gem "irb"
gem "rake", ">= 13.0"

group :development do
  gem "github_changelog_generator"
  gem "redcarpet"
  gem "rubocop", require: false
  gem "rubocop-rake", ">= 0.7.1", require: false
  gem "rubocop-rspec", ">= 3.11", require: false
  gem "yard", ">= 0.9.47"
end

group :test do
  gem "aruba"
  gem "coverage-badge", ">= 0.1.1"
  gem "rspec"
  gem "rspec-its", ">= 2.0"
  # Not in the gemspec: dota installs it by itself and works without it (Libgit::Loader).
  gem "rugged", ">= 1.9.8"
  gem "simplecov", ">= 1.3"
end

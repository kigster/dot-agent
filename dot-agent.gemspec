# frozen_string_literal: true

require_relative "lib/dot/agent/version"

Gem::Specification.new do |spec|
  spec.name = "dot-agent"
  spec.version = Dot::Agent::VERSION
  spec.authors = ["Konstantin Gredeskoul"]

  spec.summary = "Synchronize ~/.agents, ~/.claude and ~/.codex (skills, plugins, agents) across machines."
  spec.description = <<~DESCRIPTION
    dot-agent keeps the configuration of AI coding agents (Claude Code, Codex and
    others) in sync across machines: skills, plugins, sub-agents and instructions
    under ~/.agents, ~/.claude and ~/.codex, installed from a single YAML file.
    It is the successor of the agent-sync gem.
  DESCRIPTION
  spec.homepage = "https://github.com/kigster/dot-agent"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2.0"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["bug_tracker_uri"] = "https://github.com/kigster/dot-agent/issues"
  spec.metadata["changelog_uri"] = "https://github.com/kigster/dot-agent/blob/main/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"

  # Ships the files tracked by git, minus development-only ones.
  gemspec = File.basename(__FILE__)
  spec.files = IO.popen(%w[git ls-files -z], chdir: __dir__, err: IO::NULL) do |ls|
    ls.readlines("\x0", chomp: true).reject do |f|
      (f == gemspec) ||
        f.start_with?(*%w[bin/ Gemfile .gitignore .rspec .ruby-version spec/ .github/ .rubocop.yml])
    end
  end
  spec.bindir = "exe"
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]
end

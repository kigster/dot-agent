# frozen_string_literal: true

require_relative "lib/dot/agent/version"

Gem::Specification.new do |spec|
  spec.name = "dot-agent"
  spec.version = Dot::Agent::VERSION
  spec.authors = ["Konstantin Gredeskoul"]

  spec.summary = "Build a machine's coding agents, skills and plugins from one personal profile."
  spec.description = <<~DESCRIPTION
    Every coding agent keeps its own copy of the same skills, plugins and
    instructions, so the copies drift from one machine and one agent to the next.
    dot-agent installs the agents and executables a personal profile (a private git
    repository holding one YAML configuration) lists, copies the skills and plugins
    it selects into ~/.agents, and links every agent's instructions file to one
    ~/.agents/AGENTS.md. It also ships pr-review-labels, a helper that sets
    review-verdict labels on a GitHub pull request, or marks a pull request or
    an issue completed.
  DESCRIPTION
  spec.homepage = "https://dota.gent"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/kigster/dot-agent"

  spec.license = "MIT"
  spec.required_ruby_version = ">= 4.0"

  spec.metadata["allowed_push_host"] = "https://rubygems.org"
  spec.metadata["bug_tracker_uri"] = "https://github.com/kigster/dot-agent/issues"
  spec.metadata["changelog_uri"] = "https://github.com/kigster/dot-agent/blob/main/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"

  # Only what runs or gets installed: the library, the executables,
  # resources/, which holds everything copied into ~/.agents, the document
  # `dota concept explain` prints, and the library vendored to draw
  # `dota concept show`, beside the usual documents and the Rakefile. A skill's evals/
  # (test prompts and fixture repositories) stay in the repository.
  spec.files = IO.popen(%w[git ls-files -z], chdir: __dir__, err: IO::NULL) do |ls|
    ls.readlines("\x0", chomp: true).select do |f|
      next false if f.match?(%r{\Aresources/skills/[^/]+/evals/})

      f.start_with?("lib/", "exe/", "resources/", "vendor/merbmaid/", "vendor/gitleaks/") ||
        %w[README.md LICENSE.txt CHANGELOG.md Rakefile docs/dota-explanation.adoc].include?(f)
    end
  end
  spec.bindir = "exe"
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  spec.add_dependency "asciidoctor-pdf", "~> 2.3"
  # Exact: 0.1.0 is its only release, by an author we do not know, and its
  # source was read before it was added. Read the next one before moving.
  spec.add_dependency "asciidown", "= 0.1.0"
  spec.add_dependency "csv", "~> 3.3"
  spec.add_dependency "dry-cli", "~> 1.4"
  spec.add_dependency "dry-cli-autocomplete", "~> 0.6"
  spec.add_dependency "dry-cli-help", "~> 0.6"
  spec.add_dependency "dry-cli-ui", "~> 0.7"
  spec.add_dependency "inquirex", "~> 0.12.1"
  spec.add_dependency "json_schemer", "~> 2.5"
  spec.add_dependency "strings-ansi", "~> 0.2"
  # Exact: Concept::TerminalConverter overrides private methods of its
  # converter, which any release may rename.
  spec.add_dependency "tty-markdown", "= 0.7.2"
  spec.add_dependency "tty-prompt", "~> 0.23"
  spec.add_dependency "unicode-display_width", "~> 2.6"
  spec.add_dependency "zeitwerk", "~> 2.8"
end

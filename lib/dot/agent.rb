# frozen_string_literal: true

require "dry/cli"
require "dry/cli/help"
require "dry/cli/ui"
require "dry/cli/autocomplete/command"
require "zeitwerk"

# Namespace for the dot-agent gem.
module Dot
  # The dot-agent gem: one command line, `dota`, that a human runs to create
  # and manage a machine's agentic environment: coding agents, skills,
  # plugins and instructions under ~/.agents, ~/.claude and ~/.codex.
  module Agent
  end
end

loader = Zeitwerk::Loader.for_gem_extension(Dot)
loader.inflector.inflect("cli" => "CLI")
# Named after the gem so `require "dot-agent"` works; it defines no constant.
loader.ignore(File.expand_path("../dot-agent.rb", __dir__))
loader.setup

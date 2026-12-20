# frozen_string_literal: true

require_relative "agent/version"

# Namespace for the dot-agent gem.
module Dot
  # Synchronizes the configuration of AI coding agents (skills, plugins,
  # sub-agents and instructions under ~/.agents, ~/.claude and ~/.codex)
  # across machines.
  module Agent
    # Base class for every error dot-agent raises.
    class Error < StandardError; end
  end
end

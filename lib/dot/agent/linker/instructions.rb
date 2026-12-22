# frozen_string_literal: true

module Dot
  module Agent
    class Linker
      # Points every agent's global instructions file at ~/.agents/AGENTS.md:
      #
      #   ~/AGENTS.md                    the agents.md convention
      #   ~/.claude/CLAUDE.md            Claude Code
      #   $CODEX_HOME/AGENTS.md          Codex, ~/.codex by default
      #   ~/.config/AGENTS.md            Amp, which ignores XDG_CONFIG_HOME
      #   $XDG_CONFIG_HOME/opencode/...  opencode, ~/.config by default
      #   ~/.gemini/AGENTS.md            Antigravity CLI, https://antigravity.google/docs/rules/
      #   $XDG_CONFIG_HOME/agents/...    the agents.md global-path proposal
      #
      # Each link moves a real file aside first, dated, because a real file
      # there is exactly what stops the instructions reaching an agent.
      class Instructions
        # @param paths [Paths]
        # @return [Array<String>] every link, in the order made
        def self.targets(paths)
          [File.join(paths.home, "AGENTS.md"),
           File.join(paths.claude, "CLAUDE.md"),
           File.join(paths.codex, "AGENTS.md"),
           File.join(paths.home, ".config", "AGENTS.md"),
           File.join(paths.config_home, "opencode", "AGENTS.md"),
           File.join(paths.home, ".gemini", "AGENTS.md"),
           File.join(paths.config_home, "agents", "AGENTS.md")]
        end

        # @param context [Context]
        def initialize(context)
          @context = context
        end

        # @return [void]
        def call
          reporter.say(reporter.paint("Instructions", 1))
          self.class.targets(paths).each { link.call(source: paths.agents_md, dest: it, label: label(it), backup: true) }
          reporter.say
        end

        private

        # @return [Context]
        attr_reader :context

        # @return [Paths]
        def paths = context.paths

        # @return [Reporter]
        def reporter = context.reporter

        # @return [Link]
        def link = Link.new(context)

        # @param path [String]
        # @return [String] the path with the home directory shown as ~
        def label(path) = path.start_with?("#{paths.home}/") ? "~/#{path.delete_prefix("#{paths.home}/")}" : path
      end
    end
  end
end

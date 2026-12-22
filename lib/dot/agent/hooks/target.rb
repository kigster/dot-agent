# frozen_string_literal: true

module Dot
  module Agent
    class Hooks
      # An agent dota knows how to give hooks: its name in the configuration,
      # the file they go into, and what it understands of them.
      #
      # @!attribute [r] name
      #   @return [String] as the configuration's `agents:` block spells it
      # @!attribute [r] path
      #   @return [String] the file
      # @!attribute [r] dialect
      #   @return [Dialect]
      # @!attribute [r] adapter
      #   @return [String, nil] the TypeScript that runs the hooks; nil for an agent that reads JSON
      Target = Data.define(:name, :path, :dialect, :adapter) do
        # Amp reads $HOME/.config whatever XDG_CONFIG_HOME says.
        #
        # @param paths [Paths]
        # @return [Hash{String => Target}] every target by name
        def self.all(paths)
          source = ->(name) { File.join(paths.hooks_source, "#{name}.ts") }
          [
            new("claude", File.join(paths.claude, "settings.json"), Dialect::CLAUDE, nil),
            new("codex", File.join(paths.codex, "hooks.json"), Dialect::CODEX, nil),
            new("grok", File.join(paths.grok, "hooks", "dota.json"), Dialect::GROK, nil),
            new("amp", File.join(paths.home, ".config", "amp", "plugins", Claim::PLUGIN), Dialect::AMP, source["amp"]),
            new("opencode", File.join(paths.config_home, "opencode", "plugins", Claim::PLUGIN), Dialect::OPENCODE, source["opencode"]),
            new("pi", File.join(paths.pi_agent, "extensions", Claim::PLUGIN), Dialect::PI, source["pi"])
          ].to_h { [it.name, it] }
        end

        # @return [Boolean] whether it runs a generated plugin rather than reading JSON
        def plugin? = !adapter.nil?
      end
    end
  end
end

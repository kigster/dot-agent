# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      # `dota hooks [AGENT...]`, over the configuration's `hooks:` section.
      class Hooks < Command
        desc "Install the hooks the configuration declares into each coding agent"

        argument :agents, type: :array, desc: "Only these agents; every agent the configuration lists when none is named"

        option :typescript, type: :boolean, default: false,
                            desc: "Also generate a TypeScript plugin that runs the hooks in Amp, opencode and Pi"
        option :dry_run, type: :boolean, default: false, aliases: ["-n"], desc: "Say what would happen, change nothing"

        example ["", "claude codex", "--typescript", "--dry-run"]

        # @param agents [Array<String>]
        # @param typescript [Boolean]
        # @param dry_run [Boolean]
        # @param profile [String, nil]
        # @return [void]
        # @raise [ConfigError]
        def call(agents: [], typescript: false, dry_run: false, profile: nil, **)
          paths = paths(profile:)
          configuration = Sources.new(paths:, reporter:).check
          Agent::Hooks.new(paths:, reporter:).install(configuration, Array(agents), typescript:, dry_run:)
        end
      end
    end
  end
end

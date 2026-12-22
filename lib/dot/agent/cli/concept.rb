# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      # The `concept` commands. On its own it lists them, as `dota config` does.
      class Concept < Command
        desc "explain the 'dota' CLI concept visually"

        # @param args [Array<String>] words that name no subcommand
        # @return [void]
        # @raise [UsageError] when there are any
        def call(args: [], **)
          raise UsageError, "no subcommand #{args.first.inspect} in `dota concept`; use explain, show or mermaid" if args.any?

          Dry::CLI.new(CLI).call(arguments: %w[concept --help], out:, err:)
        end
      end
    end
  end
end

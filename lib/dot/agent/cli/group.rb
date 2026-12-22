# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      # A command that only holds subcommands and has a description of its own,
      # such as `concept` and `local`. On its own it lists them. The names come
      # from the registry, so registering a subcommand is all it takes to add one.
      class Group < Command
        # @param args [Array<String>] words that name no subcommand
        # @return [void]
        # @raise [UsageError] when there are any
        def call(args: [], **)
          raise UsageError, "no subcommand #{Dot::Agent::Checkout.mask(args.first).inspect} in `dota #{name}`; use #{subcommands}" if args.any?

          Dry::CLI.new(CLI).call(arguments: [name, "--help"], out:, err:)
        end

        private

        # @return [String] the word after `dota`
        def name = self.class.name.split("::").last.downcase

        # @return [String] every subcommand, as `a, b or c`
        def subcommands
          *names, last = CLI.get([name]).children.keys
          names.empty? ? last : "#{names.join(", ")} or #{last}"
        end
      end
    end
  end
end

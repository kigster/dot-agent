# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # What a configuration holds that `configure` cannot write again: keys
      # the shipped configurations lack, and agents they do not
      # name, and executables or sources they do not hold. A source counts as
      # shipped whatever its filters, since `configure` changes those itself. Those were added by hand, so a new configuration built
      # from the shipped one leaves them out.
      class Extras
        # @return [Array<String>] the blocks that are lists of named entries
        LISTS = %w[agents executables sources].freeze

        # @param shipped [Array<Hash>] every configuration the gem ships, parsed
        # @param agents [Array<String>] the agents `configure` offers
        def initialize(shipped:, agents:)
          @shipped = shipped
          @agents = agents
        end

        # @param configuration [Object] the configuration there now, parsed; anything else has no extras
        # @return [Array<String>] each extra, as `KEY` or `KIND/NAME`
        def call(configuration)
          return [] unless configuration.is_a?(Hash)

          (configuration.keys - shipped.flat_map(&:keys)).map(&:to_s) + LISTS.flat_map { extra_entries(configuration, it) }
        end

        private

        # @return [Array<Hash>]
        attr_reader :shipped

        # @return [Array<String>]
        attr_reader :agents

        # @param configuration [Hash]
        # @param kind [String]
        # @return [Array<String>]
        def extra_entries(configuration, kind)
          entries = configuration[kind]
          return [] unless entries.is_a?(Array)

          entries.grep(Hash).reject { known?(kind, it) }.filter_map { it["name"] }.map { "#{kind}/#{it}" }
        end

        # @param kind [String]
        # @param entry [Hash]
        # @return [Boolean] whether `configure` can write that entry
        def known?(kind, entry)
          return agents.include?(entry["name"]) if kind == "agents"

          shipped.flat_map { Array(it[kind]) }.any? { it.except(*Blocks::FILTERS) == entry.except(*Blocks::FILTERS) }
        end
      end
    end
  end
end

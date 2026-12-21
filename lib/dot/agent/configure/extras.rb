# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # What a configuration holds that `configure` cannot write again: keys
      # the shipped configuration lacks, and agents, executables or sources it
      # does not name. Those were added by hand, so a new configuration built
      # from the shipped one leaves them out.
      class Extras
        # @return [Array<String>] the blocks whose entries are matched by name
        LISTS = %w[agents executables sources].freeze

        # @param example [Hash] configuration.example.yml, parsed
        # @param agents [Array<String>] the agents `configure` offers
        def initialize(example:, agents:)
          @example = example
          @agents = agents
        end

        # @param configuration [Object] the configuration there now, parsed; anything else has no extras
        # @return [Array<String>] each extra, as `KEY` or `KIND/NAME`
        def call(configuration)
          return [] unless configuration.is_a?(Hash)

          (configuration.keys - example.keys).map(&:to_s) + LISTS.flat_map { extra_entries(configuration, it) }
        end

        private

        # @return [Hash]
        attr_reader :example

        # @return [Array<String>]
        attr_reader :agents

        # @param configuration [Hash]
        # @param kind [String]
        # @return [Array<String>]
        def extra_entries(configuration, kind)
          entries = configuration[kind]
          return [] unless entries.is_a?(Array)

          names = entries.filter_map { it["name"] if it.is_a?(Hash) }
          (names - known(kind)).map { "#{kind}/#{it}" }
        end

        # @param kind [String]
        # @return [Array<String>] the names `configure` can write for that block
        def known(kind)
          return agents if kind == "agents"

          Array(example[kind]).filter_map { it["name"] if it.is_a?(Hash) }
        end
      end
    end
  end
end

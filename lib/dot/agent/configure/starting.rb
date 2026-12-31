# frozen_string_literal: true

require "yaml"

module Dot
  module Agent
    module Configure
      # The small configurations the gem ships beside the complete one, one
      # YAML file each in `resources/configurations`, named after the `--flow`
      # value that picks it. Each is used whole: its sources, skills and
      # executables are not asked about, only the agents may be replaced. Several
      # are merged, see {Merger}.
      class Starting
        # @return [Array<String>] the configurations, in the order they are offered
        NAMES = %w[ruby python javascript rust go cpp claude-code codex gemini-neon].freeze

        # @param directory [String] where the files are
        # @param topics [Topics]
        def initialize(directory:, topics:)
          @directory = directory
          @topics = topics
        end

        # @param names [Array<String>] flows
        # @return [Boolean] whether they are of these configurations
        def include?(names) = names.any? && (names - NAMES).empty?

        # @param names [Array<String>] some of {NAMES}
        # @param agents [Array<String>, nil] the agents to install; nil keeps the ones it names
        # @return [Hash] the configuration document
        # @raise [ConfigError] when they cannot be combined
        def call(names, agents: nil)
          document = Merger.new.call(names.map { YAML.safe_load_file(File.join(directory, "#{it}.yml")) })
          agents ? document.merge("agents" => agents.map { topics.agent(it) }) : document
        end

        # @return [Array<Hash>] every configuration, as shipped
        def all = NAMES.map { call([it]) }

        private

        # @return [String]
        attr_reader :directory

        # @return [Topics]
        attr_reader :topics
      end
    end
  end
end

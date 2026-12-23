# frozen_string_literal: true

require "yaml"

module Dot
  module Agent
    module Configure
      # The small configurations the gem ships beside the complete one, one
      # YAML file each in `resources/configurations`, named after the `--flow`
      # value that picks it. Each is used whole: its sources, skills and
      # executables are not asked about, only the agents may be replaced.
      class Starting
        # @return [Array<String>] the configurations, in the order they are offered
        NAMES = %w[ruby python javascript rust go cpp claude-code codex gemini-neon].freeze

        # @param directory [String] where the files are
        # @param topics [Topics]
        def initialize(directory:, topics:)
          @directory = directory
          @topics = topics
        end

        # @param name [String, nil] a flow
        # @return [Boolean] whether that flow is one of these configurations
        def include?(name) = NAMES.include?(name)

        # @param name [String] one of {NAMES}
        # @param agents [Array<String>, nil] the agents to install; nil keeps the ones it names
        # @return [Hash] the configuration document
        def call(name, agents: nil)
          document = YAML.safe_load_file(File.join(directory, "#{name}.yml"))
          agents ? document.merge("agents" => agents.map { topics.agent(it) }) : document
        end

        # @return [Array<Hash>] every configuration, as shipped
        def all = NAMES.map { call(it) }

        private

        # @return [String]
        attr_reader :directory

        # @return [Topics]
        attr_reader :topics
      end
    end
  end
end

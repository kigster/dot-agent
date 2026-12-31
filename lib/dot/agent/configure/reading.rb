# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # Turns a document in the answers format into {Answers}, checking every
      # key, name and value against the blocks that can be answered.
      class Reading
        # @return [Hash{Boolean => String}] what true and false stand for
        BOOLEANS = { true => "keep", false => "drop" }.freeze

        # @param blocks [Array<Block>]
        # @param known_agents [Array<String>]
        # @param strict [Boolean] raise on what does not fit; false drops it
        def initialize(blocks:, known_agents:, strict:)
          @blocks = blocks.to_h { [it.id, it] }
          @known_agents = known_agents
          @strict = strict
        end

        # @param document [Hash]
        # @return [Answers]
        # @raise [ConfigError] when strict and something does not fit
        def call(document)
          unknown = document.keys - ["flow", "agents", *Blocks::KINDS]
          refuse("answers: #{unknown.join(", ")}: expected flow, #{Blocks::KINDS.join(", ")} or agents") if unknown.any?
          Answers.new(flows: flows(document["flow"]), choices: choices(document), agents: agents(document["agents"]))
        end

        private

        # @return [Hash{String => Block}]
        attr_reader :blocks

        # @return [Array<String>]
        attr_reader :known_agents

        # @return [Boolean]
        attr_reader :strict

        # @param value [Object] a name, or a list of them
        # @return [Array<String>] empty when there is none, or they do not fit
        def flows(value)
          return [] if value.nil?

          names = value.is_a?(Array) ? value : [value]
          names &= Flows::NAMES unless strict
          fault = Flows.fault(names)
          return Flows::NAMES & names unless fault

          refuse("flow: #{value.inspect}: #{fault}")
          []
        end

        # @param document [Hash]
        # @return [Hash{String => String}]
        def choices(document)
          Blocks::KINDS.each_with_object({}) do |kind, found|
            section = document.fetch(kind, nil) || {}
            next refuse("#{kind}: expected a mapping of names to keep, unfilter or drop") unless section.is_a?(Hash)

            section.each do |name, value|
              choice = choice("#{kind}/#{name}", value)
              found["#{kind}/#{name}"] = choice if choice
            end
          end
        end

        # @param id [String]
        # @param value [Object]
        # @return [String, nil] the choice, or nil when it is dropped as not fitting
        def choice(id, value)
          block = blocks[id]
          return refuse("#{id.sub("/", ": ")}: the shipped configuration has no such #{id.split("/").first}") unless block

          value = BOOLEANS.fetch(value, value)
          return value if block.choices.include?(value)

          refuse("#{id.sub("/", ": ")}: #{value.inspect} is not one of #{block.choices.join(", ")}")
        end

        # @param value [Object]
        # @return [Array<String>, nil]
        def agents(value)
          return nil if value.nil?
          return refuse("agents: expected a list of agent names") unless value.is_a?(Array)

          unknown = value - known_agents
          refuse("agents: #{unknown.map { it.is_a?(String) ? it : it.inspect }.join(", ")}: expected some of #{known_agents.join(", ")}") unless unknown.empty?
          value & known_agents
        end

        # @param message [String]
        # @return [nil] when not strict
        # @raise [ConfigError] when strict
        def refuse(message)
          raise ConfigError, message if strict

          nil
        end
      end
    end
  end
end

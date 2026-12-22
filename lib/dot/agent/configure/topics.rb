# frozen_string_literal: true

require "yaml"

module Dot
  module Agent
    module Configure
      # What `configure` says about each block before it asks about it, read
      # from `resources/configuration.topics.yml`: a one-line purpose per
      # source, bundled skill, executable and agent, the line an executable
      # adds to the profile's AGENTS.md, the `exists` and `installer` lines of
      # each agent, and how each `--flow` value reads in the first question.
      class Topics
        # @param file [String] the topics file
        # @return [Topics]
        # @raise [ConfigError] when the file is missing or is not a mapping
        def self.load(file)
          document = YAML.safe_load_file(file)
          raise ConfigError, "#{file}: expected a mapping of sources, skills, executables and agents" unless document.is_a?(Hash)

          new(document)
        rescue Psych::Exception, SystemCallError => e
          raise ConfigError, "#{file}: #{e.message}"
        end

        # @param document [Hash] the topics file, parsed
        def initialize(document)
          @document = document
        end

        # @param kind [String] sources, skills, executables or agents
        # @param name [String]
        # @return [String, nil] the one line that says what it is for
        def purpose(kind, name)
          entry = section(kind)[name]
          entry.is_a?(Hash) ? entry["purpose"] : entry
        end

        # @param name [String] an executable
        # @return [String, nil] the line agents read in the profile's AGENTS.md when it is installed
        def instructions(name)
          entry = section("executables")[name]
          entry["instructions"] if entry.is_a?(Hash)
        end

        # @return [Array<String>] every agent the file knows, in its order
        def agent_names = section("agents").keys

        # @param name [String] an agent the file knows
        # @return [Hash{String => String}] its `agents:` entry: name, exists and installer
        # @raise [ConfigError] when the file does not know it
        def agent(name)
          entry = section("agents").fetch(name) { raise ConfigError, "no agent named #{name.inspect}; known: #{agent_names.join(", ")}" }
          { "name" => name, "exists" => entry.fetch("exists"), "installer" => entry.fetch("installer") }
        end

        # @param flow [String]
        # @return [String] how the first question offers it
        def title(flow) = section("configurations").fetch(flow).values_at("title", "purpose").join(": ")

        # @param flow [String]
        # @return [String, nil] what to know once its configuration is written
        def note(flow) = section("configurations").dig(flow, "note")

        # @param blocks [Array<Block>]
        # @return [Array<Block>] the blocks the file says nothing about
        def missing(blocks) = blocks.reject { purpose(it.kind, it.name) }

        private

        # @return [Hash]
        attr_reader :document

        # @param kind [String]
        # @return [Hash]
        def section(kind) = document.fetch(kind, nil) || {}
      end
    end
  end
end

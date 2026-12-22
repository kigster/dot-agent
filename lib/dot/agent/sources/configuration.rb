# frozen_string_literal: true

require "yaml"

module Dot
  module Agent
    class Sources
      # A configuration file, read and checked in full on load, so a run
      # refuses a bad file before it has written anything, and every verb
      # refuses the same files: `list` reporting the sources cleanly while
      # `agents` would have refused the same file is a way to believe a typo
      # is fine.
      class Configuration
        # @param file [String, nil] the YAML file; nil or missing reads as one with no blocks
        # @return [Configuration]
        # @raise [ConfigError] when the file is empty, not a mapping or not YAML, or holds a block or an entry of another shape than {CONFIGURATION.md} says
        def self.load(file)
          return new({}) unless file && File.file?(file)

          document = YAML.safe_load_file(file)
          raise ConfigError, "the file is empty; `dota examples` prints a complete one" if document.nil?

          new(document)
        rescue Psych::Exception => e
          raise ConfigError, e.message
        end

        # @param document [Object] the parsed YAML
        # @raise [ConfigError] when it is not a mapping or carries an unknown key
        def initialize(document)
          # Half an edit is often a bare scalar or a list, and `keys` on either
          # would end the run on a NoMethodError rather than say what is wrong.
          raise ConfigError, "the top level is a #{document.class.name.downcase}, not a mapping of keys" unless document.is_a?(Hash)

          check_keys(document)
          fault = JsonValue.faults(document).first
          raise ConfigError, fault if fault

          @sources = document.fetch("sources", []).map { Source.from_yaml(it) }
          twice = sources.map { it.name.downcase }.tally.select { |_, count| count > 1 }.keys
          # Two sources one name apart only in case would share one staging
          # directory on a case-insensitive disk, and one manifest owner.
          raise ConfigError, "sources: #{twice.join(", ")} named more than once (names are compared ignoring case)" if twice.any?

          @blocks = Vocabulary::TOOL_KINDS.to_h { |kind| [kind, document.fetch(kind, []).map { Tool.from_yaml(kind, it) }] }
          reject_twins
          @named = document.keys
          @hooks = document.key?("hooks") ? Hooks.parse(document["hooks"]) : []
        end

        # @return [Array<Source>]
        attr_reader :sources

        # @return [Array<Hooks::Entry>] every handler of the `hooks:` section, in file order
        attr_reader :hooks

        # @param kind [String] "agents" or "executables"
        # @return [Array<Tool>]
        def tools(kind) = blocks.fetch(kind)

        # @param kind [String] "agents" or "executables"
        # @return [Boolean] whether the file has the block, an empty one included
        def block?(kind) = named.include?(kind)

        # Every agent this machine should be considered to have a reader in:
        # the `agents:` block. `executables:` is deliberately not part of this;
        # `bt` being on this machine says nothing about who would read a skill.
        #
        # Empty means the configuration has no `agents:` block at all, and
        # targeting is then inert rather than exclusive: a file written before
        # targeting existed should not suddenly install nothing.
        #
        # @return [Array<String>]
        def known_agents = tools("agents").map(&:name)

        private

        # @return [Hash{String => Array<Tool>}]
        attr_reader :blocks

        # @return [Array<String>] the top-level keys of the file
        attr_reader :named

        # Unknown keys first, everywhere, so a misspelled key is named as one
        # rather than reported as whatever its absence breaks.
        #
        # @param document [Hash]
        # @return [void]
        # @raise [ConfigError]
        def check_keys(document)
          Vocabulary.reject_unknown_keys(document, Vocabulary::TOP_LEVEL_KEYS, "keys nothing reads at the top level")
          { "agents" => Vocabulary::TOOL_KEYS, "executables" => Vocabulary::TOOL_KEYS, "sources" => Vocabulary::SOURCE_KEYS }.each do |block, allowed|
            check_entries(block, document[block], allowed) if document.key?(block)
          end
        end

        # @param block [String] the key they are under
        # @param entries [Object]
        # @param allowed [Array<String>]
        # @return [void]
        # @raise [ConfigError] when it is not a list of mappings, or one has an unknown key
        def check_entries(block, entries, allowed)
          raise ConfigError, "#{block}: must be a list, got #{entries.inspect}; for none, leave it out or write `#{block}: []`" unless entries.is_a?(Array)

          entries.each.with_index(1) do |entry, number|
            raise ConfigError, "#{block}: entry #{number} must be a mapping with a `name:`, got #{entry.inspect}" unless entry.is_a?(Hash)

            Vocabulary.reject_unknown_keys(entry, allowed, "#{entry["name"] || "#{block}: entry #{number}"}: keys nothing reads")
          end
        end

        # Two entries of one name are two answers to how it is installed, and
        # `dota agents update NAME` would run both.
        #
        # @return [void]
        # @raise [ConfigError]
        def reject_twins
          blocks.each do |kind, tools|
            twice = tools.map(&:name).tally.select { |_, count| count > 1 }.keys
            raise ConfigError, "#{kind}: #{twice.join(", ")} named more than once" if twice.any?
          end
        end
      end
    end
  end
end

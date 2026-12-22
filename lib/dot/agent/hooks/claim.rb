# frozen_string_literal: true

module Dot
  module Agent
    class Hooks
      # What dota added to one file: entries in a JSON file it shares with
      # others, or a whole plugin file.
      #
      # @!attribute [r] agent
      #   @return [String]
      # @!attribute [r] created
      #   @return [Boolean] whether the file was not there before
      # @!attribute [r] entries
      #   @return [Array<Entry>] empty for a plugin
      # @!attribute [r] sha256
      #   @return [Array<String>] for a plugin, the digests it may have; two only while one replaces the other
      Claim = Data.define(:agent, :created, :entries, :sha256) do
        # @param agent [String]
        # @param created [Boolean]
        # @param entries [Array<Entry>]
        # @param sha256 [Array<String>]
        def initialize(agent:, created: true, entries: [], sha256: []) = super

        # @return [Boolean]
        def plugin? = sha256.any?

        # @return [Hash] as the record holds it
        def to_record
          return { "agent" => agent, "sha256" => sha256 } if plugin?

          { "agent" => agent, "created" => created, "entries" => entries.map { it.to_h.transform_keys(&:to_s) } }
        end
      end

      # The names a claimed file can have.
      class Claim
        # @return [String] the name of every generated plugin
        PLUGIN = "dota-hooks.ts"

        # @return [Array<String>] the names of the JSON files hooks are merged into
        SETTINGS = %w[settings.json hooks.json dota.json].freeze

        # Reads one record back. The record decides what is taken out of
        # files dota shares with others, so anything odd is refused.
        #
        # @param path [Object] the file it is about
        # @param data [Object]
        # @return [Claim, nil] nil when it is not something {#to_record} wrote
        def self.read(path, data)
          return unless path.is_a?(String) && File.absolute_path?(path) && File.expand_path(path) == path && !path.match?(SafePath::UNSAFE)

          case fields(data)
          in { agent: String => agent, sha256: [String, *] => sha256 } if File.basename(path) == PLUGIN && sha256.all?(/\A\h{64}\z/)
            new(agent:, sha256:)
          in { created: true | false, agent: String => agent, entries: [Hash, *] => entries } if SETTINGS.include?(File.basename(path))
            entries = entries.map { entry(it) }
            new(agent:, created: data["created"], entries:) if entries.all?
          else nil
          end
        end

        # @param data [Object]
        # @return [Entry, nil]
        def self.entry(data)
          case fields(data)
          in { matcher: String | nil, event: String => event, handler: Hash => handler }
            Entry.new(event:, matcher: data["matcher"], handler:)
          else nil
          end
        end
        private_class_method :entry

        # @param data [Object]
        # @return [Hash{Symbol => Object}] what a pattern can match; empty when data is no mapping
        def self.fields(data) = data.is_a?(Hash) ? data.transform_keys(&:to_sym) : {}
        private_class_method :fields
      end
    end
  end
end

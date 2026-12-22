# frozen_string_literal: true

require "json"

module Dot
  module Agent
    class Hooks
      # The JSON file an agent reads its hooks from, held with everything else
      # in it: dota touches single handlers and leaves every other key, known
      # to it or not, as it was.
      class Document
        # @return [Regexp] a JSON string, which may hold a `//` that is no comment
        STRING = /"(?:[^"\\]|\\.)*"/m

        # @param text [String, nil] the file's content; nil when there is none
        # @param label [String] the file's name, for the refusal
        # @return [Document]
        # @raise [ConfigError] when it is not JSON, or its hooks have a shape dota does not know
        def self.parse(text, label)
          return new({}) if text.nil?
          # The parser skips comments, and writing the file back would lose them.
          raise ConfigError, "#{label} has comments, which dota would lose; it was not changed" if text.gsub(STRING, "").include?("/")

          data = JSON.parse(text, allow_duplicate_key: false)
          raise ConfigError, "#{label} holds hooks in a shape dota does not know; it was not changed" unless known_shape?(data)

          new(data)
        rescue JSON::ParserError, EncodingError, ArgumentError => e
          raise ConfigError, "#{label} is not valid JSON, so it was not changed: #{e.message.lines.first&.chomp}"
        end

        # @param data [Object]
        # @return [Boolean]
        def self.known_shape?(data)
          data.is_a?(Hash) && data.fetch("hooks", {}).is_a?(Hash) &&
            data.fetch("hooks", {}).values.all? { |groups| groups.is_a?(Array) && groups.all? { it.is_a?(Hash) && it["hooks"].is_a?(Array) } }
        end
        private_class_method :known_shape?

        # @param data [Hash]
        def initialize(data)
          @data = data
        end

        # @param key [String]
        # @return [Object, nil] a top-level value
        def [](key) = data[key]

        # @return [Boolean]
        def empty? = data.empty?

        # @param other [Object]
        # @return [Boolean] whether both hold the same
        def ==(other) = other.is_a?(Document) && data == other.data

        # @param entry [Entry]
        # @return [Boolean] whether exactly this handler is there
        def include?(entry) = groups(entry).any? { it["hooks"].include?(entry.handler) }

        # @param entry [Entry]
        # @return [Boolean] whether the same thing runs there with other settings
        def variant?(entry)
          data.dig("hooks", entry.event).to_a.any? do |group|
            group["hooks"].grep(Hash).any? { Entry.new(event: entry.event, matcher: group["matcher"], handler: it).variant?(entry) }
          end
        end

        # @param entries [Array<Entry>]
        # @return [void]
        def add(entries)
          entries.group_by { [it.event, it.matcher] }.each do |(event, matcher), handlers|
            group = { "matcher" => matcher, "hooks" => handlers.map(&:handler) }.compact
            ((data["hooks"] ||= {})[event] ||= []) << group
          end
        end

        # Takes out one handler, and what held nothing else.
        #
        # @param entry [Entry]
        # @return [void]
        def remove(entry)
          group = groups(entry).find { it["hooks"].include?(entry.handler) }
          group["hooks"].delete_at(group["hooks"].index(entry.handler))
          list = data["hooks"][entry.event]
          # A group with a key dota does not know may mean something without handlers.
          list.delete_if { it.equal?(group) } if group["hooks"].empty? && (group.keys - Vocabulary::GROUP_KEYS).empty?
          data["hooks"].delete(entry.event) if list.empty?
          data.delete("hooks") if data["hooks"].empty?
        end

        # @return [String] the file's content
        def to_s = "#{JSON.pretty_generate(data)}\n"

        protected

        # @return [Hash]
        attr_reader :data

        private

        # @param entry [Entry]
        # @return [Array<Hash>] the matcher groups it can be in
        def groups(entry) = data.dig("hooks", entry.event).to_a.select { it["matcher"] == entry.matcher }
      end
    end
  end
end

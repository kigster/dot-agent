# frozen_string_literal: true

module Dot
  module Agent
    class Hooks
      # Turns the `hooks:` section into entries, refusing whatever an agent
      # would quietly ignore: a hook that never runs looks exactly like one
      # that found nothing wrong.
      class Parser
        # @return [Hash{Symbol => Array(String, Proc)}] what a key must hold, in words, and the check
        KINDS = {
          text: ["a string that is not empty", -> { text?(it) }],
          texts: ["a list of strings", -> { it.is_a?(Array) && it.all?(String) }],
          boolean: ["true or false", -> { [true, false].include?(it) }],
          count: ["a whole number, 0 or more", -> { whole?(it) && !it.negative? }],
          seconds: ["a whole number of seconds from 1 to #{Vocabulary::LONGEST}, a day", -> { whole?(it) && it.between?(1, Vocabulary::LONGEST) }],
          shell: ["bash or powershell", -> { %w[bash powershell].include?(it) }],
          on_failure: ["continue or block", -> { %w[continue block].include?(it) }],
          headers: ["a mapping of strings", -> { it.is_a?(Hash) && it.keys.all?(String) && it.values.all?(String) }],
          mapping: ["a mapping that JSON can hold", -> { it.is_a?(Hash) && JsonValue.faults(it).empty? }],
          script: ["a file under the profile's src/hooks/, with no `.` or `..` parts",
                   -> { SafePath.relative?(it) && it.start_with?("src/hooks/") }]
        }.freeze

        # @param value [Object]
        # @return [Boolean]
        def self.text?(value) = value.is_a?(String) && !value.empty?

        # JSON Schema counts 5.0 as an integer, so this does too.
        #
        # @param value [Object]
        # @return [Boolean]
        def self.whole?(value) = value.is_a?(Integer) || (value.is_a?(Float) && value.finite? && value == value.floor)

        # @param section [Object] the parsed `hooks:` section
        def initialize(section)
          @section = section
        end

        # @return [Array<Entry>]
        # @raise [ConfigError]
        def call
          raise ConfigError, "hooks: must be a mapping of events, got #{section.inspect}" unless section.is_a?(Hash)

          Sources::Vocabulary.reject_unknown_keys(section, Vocabulary::EVENTS, "hooks: events no agent has")
          section.flat_map { |event, groups| list(groups, "hooks: #{event}").flat_map { group(event, it) } }
        end

        private

        # @return [Object]
        attr_reader :section

        # @param value [Object]
        # @param where [String]
        # @return [Array]
        # @raise [ConfigError] when it is not a list with something in it
        def list(value, where)
          return value if value.is_a?(Array) && value.any?

          raise ConfigError, "#{where} must be a list with at least one entry, got #{value.inspect}"
        end

        # @param event [String]
        # @param group [Object]
        # @return [Array<Entry>]
        # @raise [ConfigError]
        def group(event, group)
          raise ConfigError, "hooks: #{event}: an entry must be a mapping, got #{group.inspect}" unless group.is_a?(Hash)

          Sources::Vocabulary.reject_unknown_keys(group, Vocabulary::GROUP_KEYS, "hooks: #{event}: keys nothing reads")
          matcher = group["matcher"]
          check_matcher(matcher, event) if group.key?("matcher")

          list(group["hooks"], "hooks: #{event}: hooks:").map { Entry.new(event:, matcher:, handler: handler(event, it)) }
        end

        # @param matcher [Object]
        # @param event [String]
        # @return [void]
        # @raise [ConfigError]
        def check_matcher(matcher, event)
          raise ConfigError, "hooks: #{event}: matcher: must be a string, got #{matcher.inspect}" unless matcher.is_a?(String)
          return if Matcher.new(matcher).valid?

          raise ConfigError, "hooks: #{event}: matcher: must be names separated by `|`, or a JavaScript regular expression, got #{matcher.inspect}"
        end

        # @param event [String]
        # @param handler [Object]
        # @return [Hash] the handler, checked
        # @raise [ConfigError]
        def handler(event, handler)
          where = "hooks: #{event}"
          raise ConfigError, "#{where}: a handler must be a mapping, got #{handler.inspect}" unless handler.is_a?(Hash)

          type = handler["type"]
          keys = Vocabulary::TYPES.fetch(type) do
            raise ConfigError, "#{where}: type: #{type.inspect} is not one of #{Vocabulary::TYPES.keys.join(", ")}"
          end
          Sources::Vocabulary.reject_unknown_keys(handler, Vocabulary::COMMON_KEYS | keys.keys, "#{where}: keys nothing reads on a #{type} hook")
          check_values(handler, keys, where)
          check_presence(handler, type, where)
          check_filter(handler, event)
          handler.to_h { |key, value| [key, value.is_a?(Float) ? value.to_i : value] }
        end

        # @param handler [Hash]
        # @param keys [Hash{String => Symbol}]
        # @param where [String]
        # @return [void]
        # @raise [ConfigError]
        def check_values(handler, keys, where)
          common = { "if" => :text, "timeout" => :seconds, "statusMessage" => :text }
          handler.except("type").each do |key, value|
            words, check = KINDS.fetch(keys.merge(common).fetch(key))
            raise ConfigError, "#{where}: #{key}: must be #{words}, got #{value.inspect}" unless check.call(value)
          end
        end

        # @param handler [Hash]
        # @param type [String]
        # @param where [String]
        # @return [void]
        # @raise [ConfigError]
        def check_presence(handler, type, where)
          missing = Vocabulary::REQUIRED.fetch(type) - handler.keys
          raise ConfigError, "#{where}: a #{type} hook needs #{missing.join(" and ")}" if missing.any?
          return unless type == "command" && handler.key?("command") == handler.key?("script")

          raise ConfigError, "#{where}: a command hook needs either command: or script:, and not both"
        end

        # @param handler [Hash]
        # @param event [String]
        # @return [void]
        # @raise [ConfigError]
        def check_filter(handler, event)
          return if !handler.key?("if") || Vocabulary::TOOL_EVENTS.include?(event)

          raise ConfigError, "hooks: #{event}: if: works only on #{Vocabulary::TOOL_EVENTS.join(", ")}; " \
                             "on any other event the hook would never run"
        end
      end
    end
  end
end

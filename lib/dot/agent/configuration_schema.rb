# frozen_string_literal: true

require "json"
require "json_schemer"
require "yaml"

module Dot
  module Agent
    # Checks a configuration file against resources/configuration.schema.json,
    # the same schema an editor reads.
    class ConfigurationSchema
      # @param schema_path [String] the JSON schema
      def initialize(schema_path)
        @schema_path = schema_path
      end

      # @param config_path [String] a YAML configuration
      # @return [Array<String>] one line per violation, "<pointer> <keyword>"; empty when valid
      # @raise [ConfigError] when the file is missing or is not YAML
      def errors(config_path)
        raise ConfigError, "no configuration at #{config_path}" unless File.file?(config_path)

        violations(YAML.safe_load_file(config_path))
      rescue Psych::Exception => e
        raise ConfigError, "#{config_path} is not valid YAML: #{e.message}"
      end

      # @param config_path [String] a YAML configuration
      # @return [void]
      # @raise [ConfigError] when the file is missing, not YAML, or breaks the schema
      def check!(config_path)
        found = errors(config_path)
        return if found.empty?

        raise ConfigError, "#{config_path} breaks the schema:\n#{found.map { "  #{it}" }.join("\n")}"
      end

      # The same check for a configuration that is not on disk yet, such as
      # the one `generate` is about to write.
      #
      # @param document [Object] an in-memory configuration
      # @return [void]
      # @raise [ConfigError] when it breaks the schema
      def validate!(document)
        found = violations(document)
        raise ConfigError, "the configuration breaks the schema:\n#{found.map { "  #{it}" }.join("\n")}" if found.any?
      end

      # @param document [Object]
      # @return [Array<String>] one line per violation
      def violations(document)
        found = beyond_json(document)
        return found if found.any?

        found = schemer.validate(document).map { "#{it["data_pointer"].then { |at| at.empty? ? "/" : at }} #{it["type"]}" }
        return found if found.any? || !document.is_a?(Hash)

        found << "/sources duplicate-name" if duplicate_names?(document)
        found + bad_matchers(document)
      end

      private

      # YAML writes `.inf`, `-.inf` and `.nan`; JSON has no such numbers, and
      # the schema library raises FloatDomainError on one instead of refusing it.
      #
      # @param node [Object] a document, or a part of it
      # @param pointer [String] where node sits, as a JSON pointer
      # @return [Array<String>] one line per number JSON cannot express
      def beyond_json(node, pointer = "")
        case node
        when Hash then node.flat_map { |key, value| beyond_json(value, "#{pointer}/#{key.to_s.gsub("~", "~0").gsub("/", "~1")}") }
        when Array then node.each_with_index.flat_map { |value, index| beyond_json(value, "#{pointer}/#{index}") }
        when Float then node.finite? ? [] : ["#{pointer.sub(/\A\z/, "/")} #{node} is not a JSON number"]
        else []
        end
      end

      # JSON Schema's uniqueItems compares whole entries, and two entries with
      # one name and different repositories are still one staging directory.
      #
      # @param document [Hash] a document the schema has already accepted
      # @return [Boolean]
      def duplicate_names?(document)
        names = Array(document["sources"]).map { it["name"].downcase }
        names.uniq.size != names.size
      end

      # The schema's `format: regex` looks at the characters of a pattern and
      # not at how they fit together: it takes `a|*`.
      #
      # @param document [Hash] a document the schema has already accepted
      # @return [Array<String>] one line per matcher that is no regular expression
      def bad_matchers(document)
        document.fetch("hooks", {}).flat_map do |event, groups|
          groups.each_with_index.filter_map do |group, index|
            "/hooks/#{event}/#{index}/matcher regex" if group.key?("matcher") && !Hooks.matcher?(group["matcher"])
          end
        end
      end

      # @return [String]
      attr_reader :schema_path

      # The schema's patterns are ECMA-262, the dialect editors read them in,
      # where `^` and `$` anchor the whole string. Ruby's own `^` and `$`
      # anchor lines, so "../x\nok" would pass a path pattern here and fail
      # in every editor and in the installer's own checks.
      #
      # @return [JSONSchemer::Schema]
      def schemer = @schemer ||= JSONSchemer.schema(JSON.parse(File.read(schema_path)), regexp_resolver: "ecma")
    end
  end
end

# frozen_string_literal: true

require "yaml"

module Dot
  module Agent
    class Gather
      # Adds sources to a configuration as text, so that comments, order and
      # spacing stay as somebody wrote them. The YAML parser says where the list
      # ends; the lines are put in there, and the result is parsed again and
      # must be the old document plus the new sources. When it is not, or the
      # list is written in a way this does not know, the file is refused and
      # the lines are printed for a person to add.
      class ConfigurationText
        # @return [String] the comment above what is added
        COMMENT = "# Copied into the profile by `dota local gather`."

        # @param text [String] valid YAML with a mapping at the top
        def initialize(text)
          @text = text
        end

        # @param entries [Array<Hash{String => String}>]
        # @return [String] the new text
        # @raise [ConfigError] when they cannot be added without touching anything else
        def add_sources(entries)
          expected = YAML.safe_load(text).then { it.merge("sources" => Array(it["sources"]) + entries) }
          attempts(entries).find { parsed(it) == expected } || refuse!(entries)
        end

        private

        # @return [String]
        attr_reader :text

        # @param candidate [String]
        # @return [Object, nil]
        def parsed(candidate)
          YAML.safe_load(candidate)
        rescue Psych::Exception
          nil
        end

        # @param entries [Array<Hash{String => String}>]
        # @return [Array<String>] texts to try, the best first
        def attempts(entries)
          top = YAML.parse(text).root
          key, list = top.children.each_slice(2).find { |name, _| name.is_a?(Psych::Nodes::Scalar) && name.value == "sources" }
          return [at_the_end(entries, top.start_column)] unless key
          return in_brackets(entries, list) if flow?(top) || (flow?(list) && list.children.any?)
          return [below(entries, last_line(list), list.start_column)] if list.is_a?(Psych::Nodes::Sequence) && list.children.any?

          [in_place_of_nothing(entries, key, list)]
        end

        # @return [Array<String>] each with its line ending
        def lines = text.lines

        # @return [String] the line ending of the file
        def ending = text.include?("\r\n") ? "\r\n" : "\n"

        # @param node [Psych::Nodes::Node]
        # @return [Boolean] whether it is written in brackets
        def flow?(node) = node.respond_to?(:style) && node.children.is_a?(Array) && node.style == Psych::Nodes::Sequence::FLOW

        # @param entries [Array<Hash{String => String}>]
        # @param column [Integer] how far the dashes are indented
        # @return [Array<String>] lines
        def block(entries, column)
          indent = " " * column
          ["#{indent}#{COMMENT}", *entries.flat_map { |entry| entry.map.with_index { |(key, value), at| "#{indent}#{at.zero? ? "- " : "  "}#{key}: #{value}" } }]
            .map { "#{it}#{ending}" }
        end

        # @param entries [Array<Hash{String => String}>]
        # @param column [Integer]
        # @return [String]
        def at_the_end(entries, column)
          "#{terminated(lines).join}#{ending}#{" " * column}sources:#{ending}#{block(entries, column + 2).join}"
        end

        # @param entries [Array<Hash{String => String}>]
        # @param line [Integer] the last line of the list
        # @param column [Integer]
        # @return [String]
        def below(entries, line, column)
          # A comment further in than the dashes is about the entry above it.
          line += 1 while lines[line + 1]&.match?(/\A {#{column + 1},}#/)
          before = terminated(lines[0..line])
          [*before, ending, *block(entries, column), *lines[(line + 1)..]].join
        end

        # `sources:`, `sources: []` or `sources: ~`, perhaps with a comment behind.
        #
        # @param entries [Array<Hash{String => String}>]
        # @param key [Psych::Nodes::Scalar]
        # @param list [Psych::Nodes::Node]
        # @return [String]
        def in_place_of_nothing(entries, key, list)
          line = key.start_line
          head = lines[line].sub(/\A(\s*[^:]+:)(?:[ \t]*(?:\[\s*\]|~|null|Null|NULL))?/, "\\1")
          rest = list.is_a?(Psych::Nodes::Sequence) && list.end_line != line ? nil : lines[(line + 1)..]
          return text unless rest

          [*lines[0...line], *terminated([head]), *block(entries, key.start_column + 2), *rest].join
        end

        # @param entries [Array<Hash{String => String}>]
        # @param list [Psych::Nodes::Node, nil]
        # @return [Array<String>] with and without a comma in front, since the list may end in one
        def in_brackets(entries, list)
          return [] unless list.is_a?(Psych::Nodes::Sequence)

          added = entries.map { |entry| "{#{entry.map { |key, value| "#{key}: #{value}" }.join(", ")}}" }.join(", ")
          ["", " ", ", "].map do |separator|
            changed = lines
            changed[list.end_line] = changed[list.end_line].dup.insert(list.end_column - 1, "#{separator}#{added}")
            changed.join
          end
        end

        # @param some [Array<String>]
        # @return [Array<String>] the same, the last one with a line ending
        def terminated(some)
          return some if some.empty? || some.last.end_with?("\n")

          [*some[0...-1], "#{some.last}#{ending}"]
        end

        # The parser puts the end of a list at whatever comes after it, so the
        # last line is that of its last value.
        #
        # @param node [Psych::Nodes::Node]
        # @return [Integer]
        def last_line(node)
          node = node.children.last while node.children&.any? && !flow?(node)
          line = node.end_column.zero? && node.end_line > node.start_line ? node.end_line - 1 : node.end_line
          line -= 1 while line.positive? && lines[line].to_s.strip.empty?
          line
        end

        # @param entries [Array<Hash{String => String}>]
        # @return [void]
        # @raise [ConfigError]
        def refuse!(entries)
          raise ConfigError, "the configuration's `sources:` is written in a way dota will not edit. Nothing was copied; " \
                             "add these sources yourself, then run it again:\n#{block(entries, 2).join}"
        end
      end
    end
  end
end

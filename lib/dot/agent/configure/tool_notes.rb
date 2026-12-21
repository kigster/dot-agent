# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # Keeps one section of the profile's `config/AGENTS.md` in step with the
      # configuration: "Tools this profile installs", one line per installed
      # executable whose {Topics} entry carries instructions. Everything else
      # in the file stays as the person wrote it.
      class ToolNotes
        # @return [String] the section's heading
        HEADING = "## Tools this profile installs"

        # @return [Regexp] a heading that ends the section: level one or two
        ENDS = /\A\#{1,2}\s/

        # @param topics [Topics]
        def initialize(topics:)
          @topics = topics
        end

        # @param text [String] the profile's AGENTS.md as it is
        # @param configuration [Hash]
        # @return [String] the same text with the section rewritten, added or removed
        def call(text, configuration)
          notes = configuration.fetch("executables", []).filter_map { topics.instructions(it.fetch("name")) }
          section = notes.empty? ? [] : ["#{HEADING}\n", "\n", *notes.map { "- #{it}\n" }]
          lines = text.lines
          start = lines.index { it.chomp == HEADING }
          return append(lines, section) unless start

          finish = ((start + 1)...lines.size).find { ENDS.match?(lines[it]) } || lines.size
          tail = lines[finish..]
          joined = lines[...start] + section + (section.empty? || tail.empty? ? [] : ["\n"]) + tail
          "#{joined.join.rstrip}\n"
        end

        private

        # @return [Topics]
        attr_reader :topics

        # @param lines [Array<String>]
        # @param section [Array<String>]
        # @return [String]
        def append(lines, section)
          body = lines.join.rstrip
          return "#{body}\n" if section.empty?

          "#{"#{body}\n\n" unless body.empty?}#{section.join}"
        end
      end
    end
  end
end

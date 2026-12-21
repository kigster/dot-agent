# frozen_string_literal: true

Dot::Agent::Concept::Library.load("strings-ansi")
Dot::Agent::Concept::Library.load("unicode/display_width")

module Dot
  module Agent
    module Concept
      # Breaks text into lines between words. Colour codes take no room, and a
      # word longer than the line, such as an address, stays whole.
      module LineWrapper
        module_function

        # @param text [String] line breaks in it are kept
        # @param width [Integer]
        # @return [Array<String>]
        #
        # @example
        #   LineWrapper.wrap("one two three", 7) #=> ["one two", "three"]
        def wrap(text, width)
          text.lines.flat_map do |line|
            line.split.each_with_object([+""]) do |word, lines|
              if lines.last.empty? then lines.last << word
              elsif length(lines.last) + 1 + length(word) <= width then lines.last << " " << word
              else lines << +word
              end
            end
          end
        end

        # @param text [String]
        # @return [Integer] the columns it takes on a terminal
        def length(text) = Unicode::DisplayWidth.of(::Strings::ANSI.sanitize(text))
      end
    end
  end
end

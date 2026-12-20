# frozen_string_literal: true

module Dot
  module Agent
    class Copier
      # Merges two Markdown documents by heading: the second is appended to
      # the first, and any section of the first whose heading the second
      # repeats, at the same level, is removed with its subsections. A level-1
      # heading titles a whole document and is never a section to replace, so
      # a profile that repeats the generic title adds to it rather than
      # replacing all of it. Headings inside fenced code blocks are text; a
      # fence closes only on its own character, at least as long as it opened.
      #
      # @example
      #   Dot::Agent::Copier::Sections.merge("# A\n## Tone\nterse\n", "## Tone\nwarm\n")
      #   #=> ["# A\n\n## Tone\nwarm\n", ["Tone"]]
      module Sections
        # @return [Regexp] an ATX heading: its hashes and its text
        HEADING = /\A(?<hashes>\#{1,6})\s+(?<title>.+?)\s*#*\s*\z/

        # @return [Regexp] a line that opens or closes a fenced code block: its marker, and what follows
        FENCE = /\A {0,3}(?<marker>`{3,}|~{3,})(?<rest>.*)\z/

        module_function

        # @param base [String] the generic document
        # @param additions [String] the document whose sections win
        # @return [Array(String, Array<String>)] the merged text, and the headings it replaced, in order
        def merge(base, additions)
          wanted = headings(additions.lines).map { [it[:level], it[:title]] }
          lines = base.lines
          replaced = []
          headings(lines).reverse_each do |heading|
            next if heading[:level] == 1 || !wanted.include?([heading[:level], heading[:title]])

            replaced.unshift(heading[:title])
            lines.slice!(heading[:index]...section_end(lines, heading))
          end
          [join(lines.join, additions), replaced.uniq]
        end

        # @param lines [Array<String>]
        # @return [Array<Hash>] each heading's line index, level and title
        def headings(lines)
          fence = nil
          lines.each_with_index.filter_map do |line, index|
            fence = fence_after(fence, line.chomp)
            match = !fence && HEADING.match(line.chomp)
            { index:, level: match[:hashes].size, title: match[:title] } if match
          end
        end

        # @param open [String, nil] the marker of the fence the line is inside, if any
        # @param line [String]
        # @return [String, nil] the marker of the fence still open after this
        #   line; a fence line itself is never a heading either way
        def fence_after(open, line)
          match = FENCE.match(line)
          return open unless match
          return match[:marker] unless open

          closes = match[:marker][0] == open[0] && match[:marker].size >= open.size && match[:rest].strip.empty?
          closes ? nil : open
        end

        # @param lines [Array<String>]
        # @param heading [Hash]
        # @return [Integer] the index of the first line past the section
        def section_end(lines, heading)
          later = headings(lines).find { it[:index] > heading[:index] && it[:level] <= heading[:level] }
          later ? later[:index] : lines.size
        end

        # @param first [String]
        # @param second [String]
        # @return [String] both, one blank line apart, ending in a newline;
        #   the first alone when the second is blank
        def join(first, second)
          return "#{first.rstrip}\n" if second.strip.empty?

          "#{first.rstrip}\n\n#{second.strip}\n"
        end
      end
    end
  end
end

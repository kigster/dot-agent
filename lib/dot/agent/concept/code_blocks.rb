# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # Tells the code blocks in asciidown's output from the rest, so that a
      # correction of the text leaves code as it was written. It is no general
      # Markdown reader: it knows only the fences asciidown writes, backticks at
      # the start of a line or of a quote, not `~~~` or a fence below a list item.
      module CodeBlocks
        # @return [Regexp] the first line of a code block, perhaps inside quotes
        OPENING = /\A(?:> )*(?<fence>`{3,})[^`]*$/

        module_function

        # A block ends at a fence as long as the one it began with: a shorter
        # one is part of the code. asciidown makes the outer fence the longer.
        #
        # @param markdown [String] as asciidown writes it
        # @yieldparam line [String] a line outside every code block, with its line break
        # @yieldreturn [String] what replaces it
        # @return [String]
        #
        # @example
        #   CodeBlocks.outside("a\n```\na\n```\n", &:upcase) #=> "A\n```\na\n```\n"
        def outside(markdown)
          fence = nil
          markdown.lines.map do |line|
            if fence
              fence = nil if line.match?(/\A[> ]*#{fence}`*$/)
              line
            else
              fence = line[OPENING, :fence]
              fence ? line : yield(line)
            end
          end.join
        end
      end
    end
  end
end

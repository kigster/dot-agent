# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # Tells the code blocks of a Markdown document from the rest, so that a
      # correction of the text leaves code as it was written.
      module CodeBlocks
        # @return [Regexp] the first line of a code block, perhaps inside quotes
        OPENING = /\A(?:> )*(?<fence>`{3,})[^`]*$/

        module_function

        # A block ends at a fence as long as the one it began with: a shorter
        # one is part of the code. asciidown makes the outer fence the longer.
        #
        # @param markdown [String]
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

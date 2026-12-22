# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # Indents nested Markdown lists far enough. asciidown moves each level in
      # by two columns, which is right below a bullet; below `1.` CommonMark
      # and kramdown need three, and read anything less as no nesting at all.
      module ListIndentation
        # @return [Regexp] a list item, perhaps inside quotes
        ITEM = /\A(?<quote>(?:> )*)(?<indent> *)(?<marker>\*|\d+\.) (?<text>.*)/m

        # @return [Regexp] the first or last line of a code block
        FENCE = /\A(?:> )*```/

        # @return [Integer] the columns asciidown indents one level by
        STEP = 2

        module_function

        # @param markdown [String] as asciidown writes it
        # @return [String]
        #
        # @example
        #   ListIndentation.fix("1. one\n  * below\n") #=> "1. one\n   * below\n"
        def fix(markdown)
          widths = []
          code = false
          markdown.lines.map do |line|
            code = !code if line.match?(FENCE)
            item = ITEM.match(line) unless code
            next line unless item

            widths = widths.first(item[:indent].length / STEP)
            fixed = "#{item[:quote]}#{" " * widths.sum}#{item[:marker]} #{item[:text]}"
            widths << (item[:marker].length + 1)
            fixed
          end.join
        end
      end
    end
  end
end

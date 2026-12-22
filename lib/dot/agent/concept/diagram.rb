# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # One drawing: boxes and arrows, lines without trailing spaces.
      #
      # @!attribute [r] title
      #   @return [String]
      # @!attribute [r] lines
      #   @return [Array<Array<Array(String, Symbol)>>] each line as runs of text, each with the
      #     kind of the box it is part of, or nil outside the boxes
      Diagram = Data.define(:title, :lines) do
        # @yieldparam text [String] a run of text inside a box
        # @yieldparam kind [Symbol] the kind of the box
        # @yieldreturn [String] the same text, painted
        # @return [String] the drawing, plain without a block
        def drawing
          lines.map { |runs| runs.map { |text, kind| kind && block_given? ? yield(text, kind) : text }.join }.join("\n")
        end

        # @return [Integer] the length of the longest line
        def width = drawing.lines(chomp: true).map(&:length).max
      end
    end
  end
end

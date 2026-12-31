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
        # @return [String] the drawing, plain
        def drawing = lines.map { |runs| runs.map(&:first).join }.join("\n")

        # @return [Integer] the length of the longest line
        def width = drawing.lines(chomp: true).map(&:length).max
      end
    end
  end
end

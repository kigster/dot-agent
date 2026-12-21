# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # One drawing.
      #
      # @!attribute [r] title
      #   @return [String]
      # @!attribute [r] drawing
      #   @return [String] boxes and arrows, lines without trailing spaces
      Diagram = Data.define(:title, :drawing) do
        # @return [Integer] the length of the longest line
        def width = drawing.lines(chomp: true).map(&:length).max
      end
    end
  end
end

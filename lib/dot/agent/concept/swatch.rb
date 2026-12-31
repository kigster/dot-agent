# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # What one colour of a page stands for.
      #
      # @!attribute [r] name
      #   @return [String] the Mermaid and CSS class
      # @!attribute [r] label
      #   @return [String] what the legend calls it
      # @!attribute [r] box
      #   @return [String] the background, `#rrggbb`
      # @!attribute [r] text
      #   @return [String] the colour of the text on it
      Swatch = Data.define(:name, :label, :box, :text)
    end
  end
end

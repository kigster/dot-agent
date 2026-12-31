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
      # @!attribute [r] pill
      #   @return [Boolean] whether it is drawn as a pill, as GitHub draws a label, and not as a box
      Swatch = Data.define(:name, :label, :box, :text, :pill) do
        # @param pill [Boolean]
        # @param rest [Hash] the other attributes
        def initialize(pill: false, **rest) = super
      end
    end
  end
end

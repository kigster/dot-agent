# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # A fixed colour of the 256-colour terminal palette. The first 16 are left
      # out, since every terminal theme changes them.
      #
      # @!attribute [r] index
      #   @return [Integer] 16 to 255
      PaletteColor = Data.define(:index) do
        # The palette holds a cube of six levels a channel, then 24 greys.
        #
        # @return [String] the same colour for a web page
        #
        # @example
        #   PaletteColor.new(index: 124).hex #=> "#af0000"
        def hex
          levels = [0, 95, 135, 175, 215, 255]
          cube = index - 16
          channels = index >= 232 ? [8 + (10 * (index - 232))] * 3 : [cube / 36, cube / 6 % 6, cube % 6].map { levels[it] }
          "##{channels.pack("C*").unpack1("H*")}"
        end
      end
    end
  end
end

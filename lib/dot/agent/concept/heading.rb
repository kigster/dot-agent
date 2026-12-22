# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # The heading of a diagram: bold yellow on a dark band, as on the page. The
      # band is there because yellow on a light terminal cannot be read.
      module Heading
        # @return [String] yellow, as the page has it
        FOREGROUND = "#ffd91a"

        # @return [String] the band, as the page has it
        BACKGROUND = "#1d3136"

        # @return [PaletteColor] the nearest yellow of the 256 colours
        PALETTE_FOREGROUND = PaletteColor.new(index: 220)

        # @return [PaletteColor] the nearest to the band
        PALETTE_BACKGROUND = PaletteColor.new(index: 236)

        # @return [Array<String>] what COLORTERM says where any colour can be shown
        TRUE_COLOR = %w[truecolor 24bit].freeze

        module_function

        # @param env [Hash{String => String}] read for COLORTERM
        # @return [String] the ANSI SGR code: bold, and the two colours
        def code(env)
          return "1;38;5;#{PALETTE_FOREGROUND.index};48;5;#{PALETTE_BACKGROUND.index}" unless TRUE_COLOR.include?(env["COLORTERM"])

          "1;38;2;#{channels(FOREGROUND)};48;2;#{channels(BACKGROUND)}"
        end

        # @param hex [String] "#rrggbb"
        # @return [String] the three channels, as SGR takes them
        def channels(hex) = hex.scan(/\h\h/).map(&:hex).join(";")
      end
    end
  end
end

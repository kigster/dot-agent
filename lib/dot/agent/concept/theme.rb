# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # The colours the page has in the dark, for the terminal: `concept show`
      # paints its own background, so it looks the same whatever the terminal's is.
      class Theme
        # @return [Hash{Symbol => String}] by the name of the page's variable, which `theme_spec` compares
        COLORS = {
          paper: "#12104a", panel: "#1b1963", ink: "#f3f2ff", quiet: "#bdbaf2", edge: "#8f8ce6", signal: "#ffd91a", dota: "#e3b116"
        }.freeze

        # @return [Array<String>] what COLORTERM says where any colour can be shown
        TRUE_COLOR = %w[truecolor 24bit].freeze

        # @param env [Hash{String => String}] read for COLORTERM; without its promise the nearest of the 256 colours is used
        def initialize(env)
          @exact = TRUE_COLOR.include?(env["COLORTERM"])
        end

        # @param color [Symbol] of the text, one of {COLORS}
        # @param ground [Symbol] behind it
        # @param bold [Boolean]
        # @return [String] the ANSI SGR code
        def code(color, ground, bold: false) = [("1" if bold), "38;#{channels(color)}", "48;#{channels(ground)}"].compact.join(";")

        private

        # @return [Boolean]
        attr_reader :exact

        # @param color [Symbol]
        # @return [String] as SGR takes it after 38 or 48
        def channels(color)
          hex = COLORS.fetch(color)
          exact ? "2;#{hex.scan(/\h\h/).map(&:hex).join(";")}" : "5;#{PaletteColor.nearest(hex).index}"
        end
      end
    end
  end
end

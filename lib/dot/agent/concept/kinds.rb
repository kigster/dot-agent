# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # What a box of a flowchart stands for. A flowchart says it with a Mermaid
      # class, `id[ label ]:::git`; the page has the same classes and colours.
      #
      # The backgrounds stay apart for people who see red and green alike: they
      # differ in lightness, or in blue, and not in hue alone.
      module Kinds
        # One kind, and how a box of it looks.
        #
        # @!attribute [r] name
        #   @return [Symbol] the Mermaid class
        # @!attribute [r] label
        #   @return [String] what the legend calls it
        # @!attribute [r] foreground
        #   @return [PaletteColor] of the text
        # @!attribute [r] background
        #   @return [PaletteColor]
        Kind = Data.define(:name, :label, :foreground, :background) do
          # @return [String] the ANSI SGR code of the two colours
          def code = "38;5;#{foreground.index};48;5;#{background.index}"

          # @return [Swatch] the same on a page
          def swatch = Swatch.new(name: name.to_s, label:, box: background.hex, text: foreground.hex)
        end

        # @return [PaletteColor]
        WHITE = PaletteColor.new(index: 231)

        # @return [PaletteColor]
        BLACK = PaletteColor.new(index: 16)

        # @return [Hash{Symbol => Kind}] in the order of the legend
        KINDS = [
          [:dota, "dota command", WHITE, 24],
          [:git, "dota command that runs git", BLACK, 214],
          [:destructive, "destructive command", WHITE, 124],
          [:note, "note", BLACK, 252],
          [:repository, "repository", WHITE, 92]
        ].to_h do |name, label, foreground, index|
          [name, Kind.new(name:, label:, foreground:, background: PaletteColor.new(index:))]
        end.freeze

        module_function

        # @return [Array<Kind>] in the order of the legend
        def all = KINDS.values

        # @param name [Symbol, String]
        # @return [Kind]
        # @raise [Error] when there is none of that name
        def fetch(name)
          KINDS.fetch(name.to_sym) { raise Error, "unknown kind #{name.to_s.inspect}; a box is one of #{KINDS.keys.join(", ")}" }
        end
      end
    end
  end
end

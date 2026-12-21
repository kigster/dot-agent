# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # Draws the Mermaid flowcharts of a directory, in file name order. A
      # flowchart names itself in a `%% title: ...` comment.
      class Diagrams
        include Enumerable

        # Boxes one line tall and close together. The labels in the flowcharts
        # carry a space at each end, which merbmaid's own padding would add
        # above and below the text as well.
        #
        # @return [Hash{Symbol => Integer}]
        LAYOUT = { padding_x: 4, padding_y: 2, box_border_padding: 0 }.freeze

        # @return [Regexp]
        TITLE = /^%% title: (.+)$/

        # @param directory [String] holds the `.mmd` files
        # @param renderer [String] the absolute path of merbmaid, so that the
        #   vendored copy is loaded whatever gems are installed
        def initialize(directory:, renderer:)
          @directory = directory
          @renderer = renderer
        end

        # @yieldparam diagram [Diagram]
        # @return [Enumerator, Array<Diagram>]
        def each(&) = diagrams.each(&)

        # @return [Integer] the columns the widest diagram needs
        def width = map(&:width).max

        private

        # @return [String]
        attr_reader :directory

        # @return [String]
        attr_reader :renderer

        # @return [Array<Diagram>]
        def diagrams
          @diagrams ||= Dir.glob(File.join(directory, "*.mmd")).map { draw(File.read(it, encoding: Encoding::UTF_8)) }
        end

        # @param source [String] a Mermaid flowchart
        # @return [Diagram]
        def draw(source)
          require renderer
          Diagram.new(title: source[TITLE, 1], drawing: ::Merbmaid.render(source, **LAYOUT).gsub(/ +$/, ""))
        end
      end
    end
  end
end

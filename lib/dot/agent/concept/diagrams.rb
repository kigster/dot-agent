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
          @diagrams ||= flowcharts.map { draw(it) }
        end

        # @return [Array<String>] the files, in name order
        # @raise [Error] when there are none
        def flowcharts
          files = Dir.glob(File.join(directory, "*.mmd"))
          files.empty? ? raise(Error, "no flowcharts in #{directory}; reinstall dot-agent") : files
        end

        # @param file [String] a Mermaid flowchart
        # @return [Diagram]
        # @raise [Error] when it has no title, or merbmaid is missing
        def draw(file)
          source = File.read(file, encoding: Encoding::UTF_8)
          title = source[TITLE, 1] || raise(Error, "#{file} has no `%% title:` line")
          Library.load(renderer)
          Diagram.new(title:, drawing: ::Merbmaid.render(source, **LAYOUT).gsub(/ +$/, ""))
        end
      end
    end
  end
end

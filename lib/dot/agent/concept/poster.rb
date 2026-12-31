# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # The page of `concept mermaid`, painted in a terminal: a band with the title
      # and the legend, then each diagram on a panel under its heading. Every line
      # is painted over its whole width.
      class Poster
        # @return [Integer] the columns left free at each side, where there is room
        MARGIN = 2

        # @return [Regexp] what an arrow is drawn with; anything else outside a box is what the arrow says
        ARROW = /[\u2500-\u25FF]+/

        # @return [String] as the page says it
        LEGEND = "The color of a box says what it stands for."

        # @param title [String]
        # @param diagrams [Diagrams]
        # @param theme [Theme]
        # @param columns [Integer] the width of the terminal
        def initialize(title:, diagrams:, theme:, columns:)
          @title = title
          @diagrams = diagrams
          @theme = theme
          @margin = columns >= content_width + (2 * MARGIN) ? MARGIN : 0
        end

        # @return [String] the poster, each line with its newline
        def to_s = [band, *diagrams.map { panel(it) }].map { "\n#{it.join("\n")}\n" }.join

        private

        # @return [String]
        attr_reader :title

        # @return [Diagrams]
        attr_reader :diagrams

        # @return [Theme]
        attr_reader :theme

        # @return [Integer]
        attr_reader :margin

        # @return [Integer] the columns between the margins
        def content_width = @content_width ||= [diagrams.width, legend.sum { |text, _| text.length }].max

        # @return [Array<String>] the lines at the top
        def band
          [[], heading(title, :ink, :paper), [], [[LEGEND, theme.code(:quiet, :paper)]], [], legend, []].map { line(it, :paper) }
        end

        # @param diagram [Diagram]
        # @return [Array<String>] its lines
        def panel(diagram)
          [[], heading(diagram.title, :signal, :panel), [], *diagram.lines.map { drawn(it) }, []].map { line(it, :panel) }
        end

        # @return [Array<Array(String, String)>] the kinds of boxes, each in its own colours
        def legend
          kinds = Kinds.all.map { [" #{it.label} ", it.code] }
          kinds.flat_map { [["  ", theme.code(:ink, :paper)], it] }.drop(1)
        end

        # @param text [String]
        # @param color [Symbol]
        # @param ground [Symbol]
        # @return [Array<Array(String, String)>] the text in bold, with the word dota in its own colour, as on the page
        def heading(text, color, ground)
          text.split(/(\bdota\b)/).reject(&:empty?).map { [it, theme.code(it == "dota" ? :dota : color, ground, bold: true)] }
        end

        # @param runs [Array<Array(String, Symbol)>] a line of a {Diagram}
        # @return [Array<Array(String, String)>]
        def drawn(runs)
          runs.flat_map do |text, kind|
            next [[text, Kinds.fetch(kind).code]] if kind

            text.split(/(#{ARROW})/o).reject(&:empty?).map { [it, theme.code(it.match?(ARROW) ? :edge : :ink, :panel)] }
          end
        end

        # @param runs [Array<Array(String, String)>] text, each with its SGR code
        # @param ground [Symbol] what the rest of the line is filled with
        # @return [String]
        def line(runs, ground)
          free = content_width - runs.sum { |text, _| text.length }
          blank = theme.code(:ink, ground)
          [[" " * margin, blank], *runs, [" " * (free + margin), blank]].reject { |text, _| text.empty? }.map { |text, code| "\e[#{code}m#{text}\e[0m" }.join
        end
      end
    end
  end
end

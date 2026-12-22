# frozen_string_literal: true

require "fileutils"
require "tmpdir"

module Dot
  module Agent
    # Explains what dota is for: in words, from one AsciiDoc document
    # (`explain`), and as diagrams of its commands, on the terminal (`show`) or in
    # the browser (`mermaid`). The facade of the `concept` commands: everything
    # behind it is reached through these three.
    #
    # The libraries that convert, colour and draw are loaded by the class that
    # uses them, so no other command waits for them.
    module Concept
      # @return [Array<Symbol>] what `explain` can produce, the default first
      FORMATS = %i[text less markdown pdf].freeze

      # @return [Integer] the widest a line of text is allowed to be
      MAXIMUM_WIDTH = 95

      # @return [Integer] below this a line holds no sentence, however narrow the terminal
      MINIMUM_WIDTH = 20

      # @return [String] the ANSI SGR code of a diagram's heading: bold yellow
      HEADING = "1;33"

      # @return [Integer] columns left free at the right of the text
      MARGIN = 5

      class << self
        # @param paths [Paths] where the document is
        # @param out [IO] where the text goes, coloured when it is a terminal
        # @param reporter [Reporter]
        # @param formats [Array<Symbol>] at most one of {FORMATS}; none means text
        # @param env [Hash{String => String}] read for NO_COLOR
        # @param columns [Integer] the width of the terminal
        # @param programs [Programs] opens files and pages text
        # @param scratch [String] the directory the generated files go below
        # @return [void]
        # @raise [UsageError] when more than one format is asked for
        # @raise [Error] when the viewer or the pager cannot be run
        #
        # @example
        #   Dot::Agent::Concept.explain(paths:, out: $stdout, reporter:, formats: [:pdf])
        def explain(paths:, out:, reporter:, formats: [], env: ENV, columns: Screen.columns(out), programs: Programs.new,
                    scratch: Dir.tmpdir)
          explanation = Explanation.new(paths.explanation)
          text = -> { explanation.text(width: text_width(columns), color: color?(out, env)) }

          case chosen(formats)
          when :text then out.puts(text.call)
          when :less then programs.page(text.call)
          when :markdown then hand_over("dota-explanation.md", scratch:, programs:, reporter:) { File.write(it, explanation.markdown) }
          when :pdf then hand_over("dota-explanation.pdf", scratch:, programs:, reporter:) { explanation.write_pdf(it) }
          end
        end

        # Prints every diagram under its heading, then what the colours mean.
        # Without colour there is nothing to explain, so no legend.
        #
        # @param paths [Paths] where the diagrams are
        # @param out [IO] where the drawings go
        # @param reporter [Reporter] told when the terminal is too narrow
        # @param env [Hash{String => String}] read for NO_COLOR
        # @param columns [Integer] the width of the terminal
        # @return [void]
        #
        # @example
        #   Dot::Agent::Concept.show(paths:, out: $stdout, reporter:)
        def show(paths:, out:, reporter:, env: ENV, columns: Screen.columns(out))
          diagrams = Diagrams.new(directory: paths.concept_diagrams, renderer: paths.merbmaid)
          painter = Reporter.new(err: out, color: color?(out, env))
          diagrams.each do |diagram|
            out.puts("", painter.paint(diagram.title.upcase, HEADING), "")
            out.puts(diagram.drawing { |text, kind| painter.paint(text, Kinds.fetch(kind).code) })
          end
          out.puts("", Kinds.all.map { painter.paint(" #{it.label} ", it.code) }.join("  ")) if painter.color
          return unless out.tty? && columns < diagrams.width

          reporter.warn("this terminal is #{columns} columns wide and the drawing needs #{diagrams.width}; widen it to see the boxes whole")
        end

        # @param paths [Paths] where the flowcharts and the page's template are
        # @param reporter [Reporter] told where the page is
        # @param programs [Programs] opens the page
        # @param scratch [String] the directory the page goes below
        # @return [void]
        # @raise [Error] when the page cannot be opened
        #
        # @example
        #   Dot::Agent::Concept.mermaid(paths:, reporter:)
        def mermaid(paths:, reporter:, programs: Programs.new, scratch: Dir.tmpdir)
          flowcharts = Diagrams.new(directory: paths.concept_diagrams, renderer: paths.merbmaid).flowcharts
          page = Page.new(template: paths.concept_page, flowcharts:)
          hand_over("dota-concept.html", scratch:, programs:, reporter:) { File.write(it, page.html) }
        end

        private

        # @param formats [Array<Symbol>]
        # @return [Symbol]
        # @raise [UsageError] when there is more than one
        def chosen(formats)
          return formats.first || FORMATS.first if formats.size < 2

          raise UsageError, "#{formats.map { "--#{it}" }.join(" and ")} exclude each other; pass one of them"
        end

        # @param out [IO]
        # @param env [Hash{String => String}]
        # @return [Boolean]
        def color?(out, env) = out.tty? && !env.key?("NO_COLOR")

        # @param columns [Integer]
        # @return [Integer]
        def text_width(columns) = (columns - MARGIN).clamp(MINIMUM_WIDTH, MAXIMUM_WIDTH)

        # Writes a file and opens it. The file stays: the viewer may read it
        # after dota has exited, so removing it is left to the system. When it
        # cannot be written, nothing stays.
        #
        # @param name [String] of the file
        # @param scratch [String]
        # @param programs [Programs]
        # @param reporter [Reporter]
        # @yieldparam file [String] the path to write
        # @return [void]
        def hand_over(name, scratch:, programs:, reporter:)
          directory = Dir.mktmpdir("dota-concept-", scratch)
          file = File.join(directory, name)
          yield file
          written = true
          programs.open(file)
          reporter.ok("opened #{file}")
        ensure
          FileUtils.remove_entry(directory) if directory && !written
        end
      end
    end
  end
end

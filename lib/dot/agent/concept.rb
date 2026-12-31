# frozen_string_literal: true

require "fileutils"
require "tmpdir"

module Dot
  module Agent
    # Explains what dota is for: in words, from one AsciiDoc document
    # (`explain`), and as diagrams of its commands, on the terminal (`show`) or in
    # the browser (`mermaid`). `sdlc` draws the review cycle and its labels. The facade of the `concept` commands: everything
    # behind it is reached through these four.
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
        # @param output [String, nil] a file to write instead of printing or opening the document; `-` is out
        # @param overwrite [Boolean] whether output may replace a file
        # @return [void]
        # @raise [UsageError] when more than one format is asked for, or output does not go with the rest
        # @raise [Error] when the viewer or the pager cannot be run, or output cannot be written
        #
        # @example Open a PDF
        #   Dot::Agent::Concept.explain(paths:, out: $stdout, reporter:, formats: [:pdf])
        # @example Save it
        #   Dot::Agent::Concept.explain(paths:, out: $stdout, reporter:, formats: [:pdf], output: "dota.pdf")
        def explain(paths:, out:, reporter:, formats: [], env: ENV, columns: Screen.columns(out), programs: Programs.new,
                    scratch: Dir.tmpdir, output: nil, overwrite: false)
          format = chosen(formats)
          raise UsageError, "--overwrite goes with -o FILE" if overwrite && !output

          explanation = Explanation.new(paths.explanation)
          return save(explanation, format, Destination.new(output, out:, reporter:, overwrite:), columns:, scratch:) if output

          text = -> { explanation.text(width: text_width(columns), color: color?(out, env)) }

          case format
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
        # @param env [Hash{String => String}] read for NO_COLOR and COLORTERM
        # @param columns [Integer] the width of the terminal
        # @return [void]
        #
        # @example
        #   Dot::Agent::Concept.show(paths:, out: $stdout, reporter:)
        def show(paths:, out:, reporter:, env: ENV, columns: Screen.columns(out))
          diagrams = Diagrams.new(directory: paths.concept_diagrams, renderer: paths.merbmaid)
          painter = Reporter.new(err: out, color: color?(out, env))
          diagrams.each do |diagram|
            out.puts("", heading(diagram, painter, env), "")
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
          page = Page.new(template: paths.concept_page, flowcharts:, title: "How you use dota", swatches: Kinds.all.map(&:swatch),
                          offline: ", or run dota concept show, which draws the same charts in the terminal")
          hand_over("dota-concept.html", scratch:, programs:, reporter:) { File.write(it, page.html) }
        end

        # @param paths [Paths] where the flowcharts and the page's template are
        # @param reporter [Reporter] told where the page is
        # @param programs [Programs] opens the page
        # @param scratch [String] the directory the page goes below
        # @return [void]
        # @raise [Error] when the page cannot be opened
        #
        # @example
        #   Dot::Agent::Concept.sdlc(paths:, reporter:)
        def sdlc(paths:, reporter:, programs: Programs.new, scratch: Dir.tmpdir)
          flowcharts = Diagrams.new(directory: paths.sdlc_diagrams, renderer: paths.merbmaid).flowcharts
          page = Page.new(template: paths.concept_page, flowcharts:, title: "Software development life cycle", swatches: Lifecycle::SWATCHES,
                          usage: Lifecycle::USAGE, intro: Lifecycle::INTRO, explained: Lifecycle::EXPLAINED)
          hand_over("dota-sdlc.html", scratch:, programs:, reporter:) { File.write(it, page.html) }
        end

        private

        # @param diagram [Diagram]
        # @param painter [Reporter]
        # @param env [Hash{String => String}]
        # @return [String] the title in capitals, on a band one space wider at each end when there is colour
        def heading(diagram, painter, env)
          title = diagram.title.upcase
          painter.color ? painter.paint(" #{title} ", Heading.code(env)) : title
        end

        # @param formats [Array<Symbol>]
        # @return [Symbol]
        # @raise [UsageError] when there is more than one
        def chosen(formats)
          return formats.first || FORMATS.first if formats.size < 2

          raise UsageError, "#{formats.map { "--#{it}" }.join(" and ")} exclude each other; pass one of them"
        end

        # @param explanation [Explanation]
        # @param format [Symbol] one of {FORMATS}
        # @param destination [Destination]
        # @param columns [Integer] the width of the terminal, which a file does not follow
        # @param scratch [String]
        # @return [void]
        # @raise [UsageError] for less, which writes no file
        def save(explanation, format, destination, columns:, scratch:)
          raise UsageError, "--less shows the text and -o writes it; pass one of them" if format == :less

          destination.check!(binary: format == :pdf)
          destination.write(
            case format
            when :markdown then explanation.markdown
            when :pdf then explanation.pdf(scratch:)
            else "#{explanation.text(width: destination.stdout? ? text_width(columns) : MAXIMUM_WIDTH, color: false).chomp}\n"
            end
          )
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

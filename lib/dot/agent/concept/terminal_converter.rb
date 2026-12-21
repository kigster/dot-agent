# frozen_string_literal: true

Dot::Agent::Concept::Library.load("tty-markdown")

module Dot
  module Agent
    module Concept
      # Lays Markdown out for a terminal with tty-markdown, and adds what its
      # 0.7.2 release lacks. It has one style for every heading and none for
      # code: `h1`, `h2`, `h3` and `code` in a theme are ignored. It wraps each
      # run of text by itself, so a paragraph holding `code` or *emphasis* runs
      # past the width, and the wrapping it uses (strings 0.2.1) raises
      # IndexError on some coloured text, so {LineWrapper} wraps here. Its tables
      # are wider than asked, and `indent: 0`, which puts the text at the left
      # edge, flattens nested lists.
      #
      # A quote or a list item lays out what it holds in the columns its prefix
      # leaves, then puts the prefix before each line, so they nest freely.
      class TerminalConverter < ::TTY::Markdown::Converter
        # @return [Hash{Symbol => Array<Symbol>}] the styles of each element
        THEME = {
          h1: %i[magenta bold underline], h2: %i[cyan bold], h3: %i[green bold], strong: %i[yellow bold],
          em: %i[yellow italic], code: %i[green], link: %i[blue underline], quote: %i[bright_black]
        }.freeze

        # @param markdown [String]
        # @param width [Integer] the longest a line may be. Headings and code
        #   blocks are not wrapped, nor is a word longer than the line broken.
        # @param color [Boolean]
        # @return [String]
        def self.render(markdown, width:, color:)
          options = { input: "KramdownExt", indent: 0, width:, enabled: color,
                      symbols: ::TTY::Markdown::SYMBOLS, theme: ::TTY::Markdown::THEME.merge(THEME) }
          document = ::Kramdown::Document.new(markdown, options)
          convert(document.root, document.options).join.gsub(/ +$/, "")
        end

        private

        # A table cell is wrapped by strings, so nothing inside one is coloured.
        #
        # @param element [Kramdown::Element]
        # @param opts [Hash]
        # @return [Array<String>]
        def inner(element, opts)
          return super unless element.type == :td

          painter = @pastel
          @pastel = ::Pastel.new(enabled: false)
          super
        ensure
          @pastel = painter if painter
        end

        # Narrows the widest columns until the table fits, so that short ones,
        # such as a command's name, stay on one line. tty-markdown shrinks them
        # all alike, and forgets the space around each cell.
        #
        # @param widths [Array<Integer>] what each column's longest line takes
        # @return [Array<Integer>]
        def distribute_widths(widths)
          available = @width - ((3 * widths.size) + 1)
          fitted = widths.dup
          fitted[fitted.index(fitted.max)] -= 1 while fitted.sum > available && fitted.max > 1
          fitted
        end

        # @param element [Kramdown::Element]
        # @param opts [Hash]
        # @return [String]
        def convert_header(element, opts)
          styles = @theme.fetch(:"h#{element.options[:level]}", @theme[:header])
          "#{@pastel.decorate(inner(element, opts).join, *styles)}\n"
        end

        # A line break in the source is a space; {#convert_p} decides where lines end.
        #
        # @param element [Kramdown::Element]
        # @return [String]
        def convert_text(element, _opts) = element.value.gsub(/\s*\n\s*/, " ")

        # @param element [Kramdown::Element]
        # @param opts [Hash]
        # @return [String]
        def convert_p(element, opts) = "#{LineWrapper.wrap(inner(element, opts).join, @width).join("\n")}\n"

        # @param element [Kramdown::Element]
        # @param opts [Hash]
        # @return [String]
        def convert_blockquote(element, opts)
          bar = "#{@pastel.decorate(@symbols[:bar], *@theme[:quote])}  "
          prefix_lines(element, opts, first: bar, rest: bar, width: 3)
        end

        # @param element [Kramdown::Element]
        # @param opts [Hash]
        # @return [String]
        def convert_li(element, opts)
          marker = opts[:parent].type == :ol ? "#{opts[:index] + 1}." : @symbols[:bullet]
          width = marker.length + 1
          prefix_lines(element, opts, first: "#{@pastel.decorate(marker, *@theme[:list])} ", rest: " " * width, width:)
        end

        # @param element [Kramdown::Element]
        # @param opts [Hash]
        # @param first [String] goes before the first line
        # @param rest [String] goes before every other line
        # @param width [Integer] the columns either takes
        # @return [String]
        def prefix_lines(element, opts, first:, rest:, width:)
          @width -= width
          lines = inner(element, opts).join.lines(chomp: true)
          lines.each_with_index.map { |line, index| "#{index.zero? ? first : rest}#{line}\n" }.join
        ensure
          @width += width
        end

        # @param element [Kramdown::Element]
        # @param opts [Hash]
        # @return [String]
        def convert_strong(element, opts) = paint_words(inner(element, opts).join, :strong)

        # @param element [Kramdown::Element]
        # @param opts [Hash]
        # @return [String]
        def convert_em(element, opts) = paint_words(inner(element, opts).join, :em)

        # @param element [Kramdown::Element]
        # @return [String]
        def convert_codespan(element, _opts) = paint_words(element.value, :code)

        # @param element [Kramdown::Element]
        # @return [String]
        def convert_codeblock(element, _opts) = "#{paint_words(element.value.chomp, :code)}\n"

        # Each word on its own, so that a line can end between any two of them
        # without a style running into the next line's bullet or bar.
        #
        # @param text [String]
        # @param style [Symbol] a key of the theme
        # @return [String]
        def paint_words(text, style) = text.gsub(/\S+/) { @pastel.decorate(it, *@theme[style]) }
      end
    end
  end
end

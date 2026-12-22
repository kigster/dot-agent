# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # Draws one flowchart with merbmaid, in boxes of one width.
      #
      # merbmaid makes a box as wide as its label, and writes the label on one
      # line. So it is given labels of one width, each a run of a character that
      # marks its box, and lays out boxes and arrows around them. The wrapped
      # text then goes where the marks are. The borders stay merbmaid's, with
      # the joints where arrows start.
      class Drawing
        # An odd number, so that a box has a middle column for its arrows.
        #
        # @return [Integer] the columns of text in a box
        TEXT_WIDTH = 23

        # @return [Integer] the rows merbmaid leaves between the borders: the label and its padding
        TEXT_ROWS = 3

        # @return [Hash{Symbol => Integer}]
        LAYOUT = { padding_x: 4, padding_y: 2, box_border_padding: 1 }.freeze

        # @return [Regexp] a box where it is defined: `[ label ]:::kind`
        BOX = /\[ *(?<label>[^\]]+?) *\](?::::(?<kind>\w+))?/

        # @return [Integer] the mark of the first box, in Unicode's private use area
        FIRST_MARK = 0xE000

        # @return [Regexp]
        MARKS = /[\u{E000}-\u{F8FF}]+/

        # One box, before it is drawn.
        #
        # @!attribute [r] kind
        #   @return [Symbol]
        # @!attribute [r] text
        #   @return [Array<String>] the lines of the label
        Box = Data.define(:kind, :text) do
          # @param row [Integer]
          # @param height [Integer] the rows between the borders
          # @return [String] what the box holds on that row, centred
          def row(row, height)
            above = (height - text.size) / 2
            (row < above ? "" : text[row - above].to_s).center(TEXT_WIDTH)
          end
        end

        # @param source [String] a Mermaid flowchart whose boxes all name their kind
        # @raise [Error] when a box has no kind, an unknown one, or a label that does not fit
        def initialize(source)
          @boxes = []
          @marked = source.gsub(BOX) do
            boxes << box(*Regexp.last_match.values_at(:label, :kind))
            "[#{(FIRST_MARK + boxes.size - 1).chr(Encoding::UTF_8) * TEXT_WIDTH}]"
          end
        end

        # @return [Array<Array<Array(String, Symbol)>>] what {Diagram#lines} holds
        # @raise [Error] when a box has no label, as one with a mistyped id has
        def lines
          check_labels
          rows = ::Merbmaid.render(marked, **LAYOUT).lines(chomp: true)
          drawn = []
          drawn.concat(rows[2]&.match?(MARKS) ? level(rows.shift(TEXT_ROWS + 2)) : [[[rows.shift, nil]]]) until rows.empty?
          drawn.map { strip(it) }
        end

        private

        # @return [Array<Box>] in the order of their marks
        attr_reader :boxes

        # @return [String] the flowchart, with marks for labels
        attr_reader :marked

        # merbmaid draws an id it has no label for as a box that holds the id.
        #
        # @return [void]
        # @raise [Error]
        def check_labels
          stray = ::Merbmaid::Parser.parse_mermaid(marked).nodes.values.find { !it.label.match?(MARKS) }
          raise Error, "the box #{stray.id} has no label; write #{stray.id}[ label ]:::kind where it first appears" if stray
        end

        # @param label [String]
        # @param kind [String, nil]
        # @return [Box]
        # @raise [Error]
        def box(label, kind)
          if label.match?(/[[:cntrl:]]/) || LineWrapper.length(label) != label.length
            raise Error, "#{label.inspect} holds a character that does not take one column"
          end
          raise Error, "the box #{label.inspect} has no kind; write :::dota, or another, after it" unless kind

          text = LineWrapper.wrap(label, TEXT_WIDTH)
          fits = text.size <= TEXT_ROWS && text.all? { it.length <= TEXT_WIDTH }
          fits ? Box.new(kind: Kinds.fetch(kind).name, text:) : raise(Error, "#{label.inspect} does not fit in a box")
        end

        # Fills in the boxes that stand side by side, and leaves out the padding
        # that none of them needs: it holds nothing but the sides of the boxes
        # and the arrows that pass between them.
        #
        # @param rows [Array<String>] border, padding, marks, padding, border
        # @return [Array<Array<Array(String, Symbol)>>]
        def level(rows)
          top, before, marks, after, bottom = rows
          places = marks.enum_for(:scan, MARKS).to_h { [Regexp.last_match.begin(0), boxes[it.ord - FIRST_MARK]] }
          height = places.values.map { it.text.size }.max
          inside = [marks, after, before].first(height).each_with_index.map do |row, index|
            runs(row, places) { it.row(index, height) }
          end
          [runs(top, places), *inside, runs(bottom, places)]
        end

        # @param row [String]
        # @param places [Hash{Integer => Box}] each box, by the column its text starts at
        # @yieldparam box [Box]
        # @yieldreturn [String] the text of the box on this row; without a block the row stays as it is
        # @return [Array<Array(String, Symbol)>]
        def runs(row, places)
          cursor = 0
          found = places.flat_map do |column, box|
            outside = row[cursor...(column - 2)]
            cursor = column + TEXT_WIDTH + 2
            inside = row[(column - 2)...cursor]
            inside[2, TEXT_WIDTH] = yield(box) if block_given?
            [[outside, nil], [inside, box.kind]]
          end
          [*found, [row[cursor..], nil]]
        end

        # @param runs [Array<Array(String, Symbol)>]
        # @return [Array<Array(String, Symbol)>] without spaces at the end of the line
        def strip(runs)
          *rest, (text, kind) = runs
          [*rest, [text.rstrip, kind]]
        end
      end
    end
  end
end

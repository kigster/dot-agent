# frozen_string_literal: true

require "tmpdir"

module Dot
  module Agent
    module Concept
      # The document that explains dota, and what it converts to. AsciiDoc is
      # the only copy; everything else is made from it when asked for.
      class Explanation
        # @param source [String] the AsciiDoc file
        def initialize(source)
          @source = source
        end

        # @return [String] GitHub Flavored Markdown
        def markdown
          Library.load("asciidown")
          converted = ::Asciidown.call(File.read(source, encoding: Encoding::UTF_8), front_matter: false)
          # A blank line of a quote that follows a paragraph comes out as a quote within the quote.
          ListIndentation.fix(CodeBlocks.outside(converted) { it.sub(/^> >$/, ">") })
        end

        # @param width [Integer] the longest a line may be; headings, code blocks and single words are not broken
        # @param color [Boolean]
        # @return [String] the document laid out for a terminal
        def text(width:, color:) = TerminalConverter.render(markdown, width:, color:)

        # The document ships with the gem, so it is trusted. Asciidoctor's safe
        # modes would refuse to write outside the current directory.
        #
        # @param file [String] where the PDF goes
        # @return [void]
        def write_pdf(file)
          Library.load("asciidoctor-pdf")
          ::Asciidoctor.convert_file(source, backend: "pdf", safe: :unsafe, to_file: file)
        end

        # @param scratch [String] the directory the PDF is made below; nothing stays there
        # @return [String] the bytes of the PDF
        def pdf(scratch:)
          Dir.mktmpdir("dota-concept-", scratch) do |directory|
            file = File.join(directory, "explanation.pdf")
            write_pdf(file)
            File.binread(file)
          end
        end

        private

        # @return [String]
        attr_reader :source
      end
    end
  end
end

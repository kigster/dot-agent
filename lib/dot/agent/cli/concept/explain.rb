# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      class Concept
        # Explains dota in words, on the terminal or in another application.
        class Explain < Command
          desc "Explain in words what dota does: on the terminal, in your own viewer, or in a file"

          option :text, type: :boolean, aliases: ["-t"], desc: "Print it as coloured text, as with no flag"
          option :less, type: :boolean, aliases: ["-l"], desc: "Show the text in less"
          option :markdown, type: :boolean, aliases: ["-m"],
                            desc: "Open it as Markdown in your default Markdown application"
          option :pdf, type: :boolean, aliases: ["-p"], desc: "Open it as a PDF in your default viewer"

          option :output, type: :string, aliases: ["-o"],
                          desc: "Write it to this file and open nothing; - is STDOUT. Without --markdown or --pdf, plain text"
          option :overwrite, type: :boolean, desc: "Let --output replace a file that exists"

          example ["", "--less", "--markdown", "--pdf", "--pdf -o dota.pdf", "--markdown -o -"]

          # @param output [String, nil] a file, or - for STDOUT
          # @param overwrite [Boolean]
          # @param options [Hash] the format flags above; at most one of the four
          # @return [void]
          # @raise [UsageError] when more than one is given
          def call(output: nil, overwrite: false, **options)
            formats = Dot::Agent::Concept::FORMATS.select { options[it] }
            Dot::Agent::Concept.explain(paths:, out:, reporter:, formats:, output:, overwrite:)
          end
        end
      end
    end
  end
end

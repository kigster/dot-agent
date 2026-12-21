# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      class Concept
        # Explains dota in words, on the terminal or in another application.
        class Explain < Command
          desc "Explain in words what dota does: on the terminal, or as Markdown or PDF in your own viewer"

          option :text, type: :boolean, aliases: ["-t"], desc: "Print it as coloured text, as with no flag"
          option :less, type: :boolean, aliases: ["-l"], desc: "Show the text in less"
          option :markdown, type: :boolean, aliases: ["-m"],
                            desc: "Open it as Markdown in your default Markdown application"
          option :pdf, type: :boolean, aliases: ["-p"], desc: "Open it as a PDF in your default viewer"

          example ["", "--less", "--markdown", "--pdf"]

          # @param options [Hash] the flags above; at most one of the four
          # @return [void]
          # @raise [UsageError] when more than one is given
          def call(**options)
            formats = Dot::Agent::Concept::FORMATS.select { options[it] }
            Dot::Agent::Concept.explain(paths:, out:, reporter:, formats:)
          end
        end
      end
    end
  end
end

# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      class Concept
        # Draws the flowcharts of `show` in a browser.
        class Mermaid < Command
          desc "Open the flowcharts of `dota concept show` in your browser, drawn by Mermaid"

          # @return [void]
          def call(**) = Dot::Agent::Concept.mermaid(paths:, reporter:)
        end
      end
    end
  end
end

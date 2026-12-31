# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      class Concept
        # Draws the review cycle and its labels in a browser.
        class Sdlc < Command
          desc "Open the software development life cycle in your browser: from an issue to the merge, with the labels of pr-review-labels"

          # @return [void]
          def call(**) = Dot::Agent::Concept.sdlc(paths:, reporter:)
        end
      end
    end
  end
end

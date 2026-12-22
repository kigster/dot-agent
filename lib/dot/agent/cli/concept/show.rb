# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      class Concept
        # Draws how the commands fit together.
        class Show < Command
          desc "Draw how you use dota, from a new machine to leaving, as boxes and arrows"

          # @return [void]
          def call(**) = Dot::Agent::Concept.show(paths:, out:, reporter:)
        end
      end
    end
  end
end

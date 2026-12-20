# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      # Prints the version.
      class Version < Command
        desc "Print the version"

        # @return [void]
        def call(**)
          out.puts(Dot::Agent::VERSION)
        end
      end
    end
  end
end

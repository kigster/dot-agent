# frozen_string_literal: true

module Dot
  module Agent
    class Selection
      # `--x` and `--no-y` on one command line: neither "only x" nor
      # "everything but y" is what was meant, so the run stops.
      class Conflict < UsageError
        # @return [Integer] 2, the shell's usage status, as the owner decided for this case
        def exit_code = 2
      end
    end
  end
end

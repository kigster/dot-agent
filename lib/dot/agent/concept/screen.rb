# frozen_string_literal: true

require "io/console"

module Dot
  module Agent
    module Concept
      # The size of the terminal.
      module Screen
        # @return [Integer] assumed when there is no terminal, or it reports no size
        DEFAULT_COLUMNS = 80

        module_function

        # @param out [IO] measured when it is a terminal
        # @param console [IO, nil] the controlling terminal, measured when out is a pipe or a file
        # @return [Integer]
        def columns(out, console: IO.console)
          reported = (out.tty? ? out : console)&.winsize&.last.to_i
          reported.positive? ? reported : DEFAULT_COLUMNS
        end
      end
    end
  end
end

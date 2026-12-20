# frozen_string_literal: true

module Dot
  module Agent
    # The user interrupted an interactive step.
    class Interrupted < Error
      # @return [Integer] 128 + SIGINT
      def exit_code = 130
    end
  end
end

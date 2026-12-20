# frozen_string_literal: true

module Dot
  module Agent
    # The command line was wrong: an unknown argument or a bad flag value.
    class UsageError < Error
      # @return [Integer] EX_USAGE
      def exit_code = 64
    end
  end
end

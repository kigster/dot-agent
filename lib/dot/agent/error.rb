# frozen_string_literal: true

module Dot
  module Agent
    # Base of every error dot-agent raises on purpose. The Launcher prints the
    # message and exits with the error's code, without a backtrace.
    class Error < StandardError
      # @return [Integer] the process exit status this error maps to
      def exit_code = 1
    end
  end
end

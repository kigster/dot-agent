# frozen_string_literal: true

module Dot
  module Agent
    # The configuration file is missing, unreadable, or says something
    # dot-agent refuses to guess its way past.
    class ConfigError < Error
      # @return [Integer] EX_CONFIG
      def exit_code = 78
    end
  end
end

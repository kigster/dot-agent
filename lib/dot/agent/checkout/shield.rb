# frozen_string_literal: true

module Dot
  module Agent
    module Checkout
      # Holds off the signals that would interrupt a cleanup. A second Ctrl-C,
      # or a TERM after an INT, must not leave a child process running or a
      # half-written directory behind, so the cleanup runs with them ignored
      # and the earlier handlers come back afterwards.
      module Shield
        # @return [Array<String>] the signals a user or a service manager sends to stop a command
        SIGNALS = %w[INT TERM HUP].freeze

        module_function

        # @yield the cleanup
        # @return [Object] what the block returns
        def hold
          previous = SIGNALS.to_h { [it, Signal.trap(it, "IGNORE")] }
          begin
            yield
          ensure
            previous.each { |signal, handler| Signal.trap(signal, handler || "DEFAULT") }
          end
        end
      end
    end
  end
end

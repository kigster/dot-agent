# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # The owner answered no. The profile stays on this machine, committed.
      class Declined < Error
        # @return [Integer] 1: the command did not do what it was asked
        def exit_code = 1
      end
    end
  end
end

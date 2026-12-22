# frozen_string_literal: true

module Dot
  module Agent
    class Purge
      # The purge ran to its end, and something confirmed for removal is still there.
      class Incomplete < Error
        # @param names [Array<String>]
        def initialize(names)
          super("not removed: #{names.join(", ")}; the reasons are above")
        end
      end
    end
  end
end

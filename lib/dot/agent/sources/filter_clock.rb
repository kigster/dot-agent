# frozen_string_literal: true

module Dot
  module Agent
    class Sources
      # How long all the filters of one source may take together. Each match
      # has its own limit, {Pattern::TIMEOUT}, but a source may hold hundreds
      # of names that each stay just under it.
      class FilterClock
        # @return [Float] seconds, for every name of one source
        LIMIT = 5.0

        # @param limit [Float]
        def initialize(limit: LIMIT)
          @left = limit
        end

        # @yield one match
        # @return [Object] what the block returns
        # @raise [Regexp::TimeoutError] when the time was used up before this match
        def time
          raise Regexp::TimeoutError, "the filters took too long together" unless @left.positive?

          started = now
          yield
        ensure
          @left -= now - started if started
        end

        private

        # @return [Float]
        def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end

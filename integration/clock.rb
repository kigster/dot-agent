# frozen_string_literal: true

module Integration
  # The time each `dota` of a journey sees: a minute after the one before it,
  # on whichever machine. What `dota` records has seconds only, so two commands
  # in a row could otherwise carry the same time, and which counts as the last
  # would depend on the speed of the machine that runs the test.
  class Clock
    # @return [Integer] seconds from one command to the next
    STEP = 60

    # @return [String] the directory of the file that moves the clock
    PRELOAD = File.join(__dir__, "preload")

    def initialize
      @ahead = 0
    end

    # @return [Hash{String => String}] the environment of the next command
    def tick
      @ahead += STEP
      { "RUBYLIB" => PRELOAD, "RUBYOPT" => "-rjourney_clock", "JOURNEY_CLOCK_AHEAD" => @ahead.to_s }
    end
  end
end

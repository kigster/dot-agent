# frozen_string_literal: true

# Loaded into a `dota` of the integration test, by RUBYOPT: its clock is as far
# ahead as {Integration::Clock} says.
Time.singleton_class.prepend(Module.new { def now(...) = super + Integer(ENV.fetch("JOURNEY_CLOCK_AHEAD")) })

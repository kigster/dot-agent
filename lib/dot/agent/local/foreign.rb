# frozen_string_literal: true

module Dot
  module Agent
    module Local
      # Changes in the way of a pull that a person has to settle. {Pull} turns
      # it into a message that says how.
      class Foreign < ConfigError
        # @return [Integer] how many files are named
        SHOWN = 5

        # @param files [Array<String>] relative to the profile, each with the reason when its name does not tell
        def initialize(files)
          super(files.first(SHOWN).join(", ") + (files.size > SHOWN ? " and #{files.size - SHOWN} more" : ""))
        end
      end
    end
  end
end

# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # A program dota needs is not installed.
      class Missing < ConfigError
        # @return [String] the program that was not found
        attr_reader :program

        # @param program [String]
        def initialize(program)
          @program = program
          super("#{program} is not on PATH")
        end
      end
    end
  end
end

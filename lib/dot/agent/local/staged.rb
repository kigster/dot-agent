# frozen_string_literal: true

module Dot
  module Agent
    module Local
      # Files of dota's of which git's index holds lines that neither HEAD
      # nor the file holds. {Pull} turns it into a message that says how to keep it.
      class Staged < ConfigError
        # @return [Array<String>] relative to the profile
        attr_reader :files

        # @param files [Array<String>] relative to the profile
        def initialize(files)
          @files = files
          super(files.join(", "))
        end
      end
    end
  end
end

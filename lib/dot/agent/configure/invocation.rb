# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    module Configure
      # What will run: the program that was found, as an absolute path, and
      # how the user would have typed it. The path is what gets spawned, so
      # the check that found the program and the run cannot disagree.
      #
      # @!attribute [r] argv
      #   @return [Array<String>] the program as found, its arguments, and the file last
      # @!attribute [r] typed
      #   @return [Array<String>] the same with the program as the user wrote it
      Invocation = Data.define(:argv, :typed) do
        # @return [String] the command as typed, naming the program that will run when it differs
        def preview
          line = Shellwords.join(typed)
          argv.first == typed.first ? line : "#{line} (runs #{argv.first})"
        end
      end
    end
  end
end

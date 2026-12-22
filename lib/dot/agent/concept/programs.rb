# frozen_string_literal: true

require "rbconfig"
require "tempfile"

module Dot
  module Agent
    module Concept
      # Hands a file to the desktop, or text to the pager.
      class Programs
        # @param runner [#call] runs an argument list attached to the terminal, waits, and raises
        #   when it fails, adding the consequence it is given
        # @param host_os [String] the system's name, as Ruby reports it
        def initialize(runner: Configure.method(:attend), host_os: RbConfig::CONFIG["host_os"])
          @runner = runner
          @host_os = host_os
        end

        # Opens a file in the application the system uses for its type.
        #
        # @param file [String]
        # @return [void]
        # @raise [Error] when the system has no known opener, or it cannot be run, or fails
        def open(file) = runner.call([opener(file), file], consequence: "open #{file} yourself")

        # Shows text in `less`, which keeps its colours, and waits for it.
        #
        # @param text [String]
        # @return [void]
        # @raise [Error] when less cannot be run, or fails
        def page(text)
          Tempfile.create(%w[dota-concept- .txt]) do |file|
            file.write(text)
            file.close
            runner.call(["less", "-R", file.path], consequence: "drop --less to print the text instead")
          end
        end

        private

        # @return [#call]
        attr_reader :runner

        # @return [String]
        attr_reader :host_os

        # @param file [String] named in the error, so it can be opened by hand
        # @return [String] the program that opens files on this system
        # @raise [Error]
        def opener(file)
          case host_os
          when /darwin/ then "open"
          when /linux|bsd/ then "xdg-open"
          else raise Error, "do not know how to open a file on #{host_os}; open #{file} yourself"
          end
        end
      end
    end
  end
end

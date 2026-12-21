# frozen_string_literal: true

require "rbconfig"
require "tempfile"

module Dot
  module Agent
    module Concept
      # Hands a file to the desktop, or text to the pager.
      class Programs
        # @param runner [#run] starts a program from an argument list, attached to the terminal
        # @param host_os [String] the system's name, as Ruby reports it
        def initialize(runner: Sources::Runner.new, host_os: RbConfig::CONFIG["host_os"])
          @runner = runner
          @host_os = host_os
        end

        # Opens a file in the application the system uses for its type.
        #
        # @param file [String]
        # @return [void]
        # @raise [Error] when the system has no known opener, or it cannot be run
        def open(file) = run(opener(file), file, otherwise: "open #{file} yourself")

        # Shows text in `less`, which keeps its colours, and waits for it.
        #
        # @param text [String]
        # @return [void]
        # @raise [Error] when less cannot be run
        def page(text)
          Tempfile.create(%w[dota-concept- .txt]) do |file|
            file.write(text)
            file.close
            leaving_interrupts { run("less", "-R", file.path, otherwise: "drop --less") }
          end
        end

        private

        # @return [#run]
        attr_reader :runner

        # @return [String]
        attr_reader :host_os

        # @param argv [Array<String>]
        # @param otherwise [String] what to do instead
        # @return [void]
        # @raise [Error] when the program is missing or fails
        def run(*argv, otherwise:)
          return if runner.run(*argv)

          raise Error, "`#{argv.first}` is not installed, or it failed; #{otherwise}"
        end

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

        # The terminal sends Ctrl-C to dota as well as to less, where it stops a
        # search. A no-op handler, not "IGNORE", which less would inherit.
        #
        # @yield the work done while dota does nothing about Ctrl-C
        # @return [Object] the block's value
        def leaving_interrupts
          previous = Signal.trap("INT") { nil }
          yield
        ensure
          Signal.trap("INT", previous || "DEFAULT")
        end
      end
    end
  end
end

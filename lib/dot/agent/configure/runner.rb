# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # Runs the editor on the terminal and waits for it to exit. There is no
      # shell, and the editor inherits STDIN, STDOUT and STDERR, so vim and
      # emacs can draw.
      class Runner
        # @param spawner [#call] starts a process and returns its pid, as Process.spawn does
        def initialize(spawner: Process.method(:spawn))
          @spawner = spawner
        end

        # @param argv [Array<String>] the program and its arguments
        # @return [void]
        # @raise [UsageError] when the program cannot be started
        # @raise [Interrupted] on Ctrl-C
        # @raise [Error] when the editor exits with an error
        def call(argv)
          status = Process.wait2(spawner.call(*argv)).last
          return if status.success?

          raise Error, "#{argv.first} exited with status #{status.exitstatus || status.termsig}; " \
                       "the file was not validated"
        rescue Errno::ENOENT, Errno::EACCES => e
          raise UsageError, "cannot run #{argv.first}: #{e.message}"
        rescue Interrupt
          raise Interrupted, "interrupted while #{argv.first} was open; the file was not validated"
        end

        private

        # @return [#call]
        attr_reader :spawner
      end
    end
  end
end

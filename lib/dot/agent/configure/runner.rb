# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # Runs the editor on the terminal and waits for it to exit. There is no
      # shell, and the editor inherits STDIN, STDOUT and STDERR, so vim and
      # emacs can draw.
      #
      # While the editor runs, Ctrl-C and Ctrl-Backslash belong to it, as in
      # git: dota ignores them and acts on how the editor ended, so the editor
      # is always waited for and never left running behind the prompt. TERM
      # and HUP sent to dota are passed on to the editor.
      #
      # Any program that takes over the terminal needs the same, so a caller
      # outside `configure` reaches this through {Configure.attend}.
      class Runner
        # @return [Array<String>] signals dota ignores while the editor runs
        IGNORED = %w[INT QUIT].freeze

        # @return [Array<String>] signals dota passes on to the editor as TERM
        FORWARDED = %w[TERM HUP].freeze

        # @param consequence [String] ends every error: what a failure means for the user
        def initialize(consequence: "the file was not validated")
          @consequence = consequence
        end

        # @param argv [Array<String>] the program and its arguments
        # @return [void]
        # @raise [UsageError] when the program cannot be started
        # @raise [Interrupted] when the editor was interrupted, or dota was told to stop
        # @raise [Error] when the editor exits with an error or is killed
        def call(argv)
          pid = nil
          stopped = false
          status = guarded(forward_to: -> { pid }, on_forward: -> { stopped = true }) do
            pid = start(argv)
            stop(pid) if stopped
            Process.wait2(pid).last
          end
          report(File.basename(argv.first), status, stopped:)
        end

        private

        # @return [String]
        attr_reader :consequence

        # @param program [String]
        # @param status [Process::Status]
        # @param stopped [Boolean] whether dota was asked to stop
        # @return [void]
        def report(program, status, stopped:)
          return if status.success? && !stopped

          if stopped || (status.signaled? && status.termsig == Signal.list["INT"])
            raise Interrupted, "interrupted while #{program} was open; #{consequence}"
          end

          raise Error, "#{program} #{how_it_ended(status)}; #{consequence}"
        end

        # @param status [Process::Status]
        # @return [String]
        def how_it_ended(status)
          return "exited with status #{status.exitstatus}" unless status.signaled?

          "was terminated by signal #{Signal.signame(status.termsig)}"
        end

        # @param argv [Array<String>]
        # @return [Integer] the pid
        # @raise [UsageError] when the program cannot be started
        def start(argv)
          Process.spawn(*argv)
        rescue SystemCallError, ArgumentError => e
          raise UsageError, "cannot run #{argv.first.inspect}: #{e.message}; #{consequence}"
        end

        # @param pid [Integer] the editor
        # @return [void]
        def stop(pid)
          Process.kill("TERM", pid)
        rescue Errno::ESRCH
          nil # it already ended
        end

        # Installs the handlers around the block and puts the old ones back.
        #
        # @param forward_to [#call] the editor's pid, once there is one
        # @param on_forward [#call] told when a stop request arrived
        # @yield the work done while the handlers are in place
        # @return [Object] the block's value
        def guarded(forward_to:, on_forward:)
          # A no-op handler, not "IGNORE": an ignored signal stays ignored in the
          # program started below, and an editor that cannot be interrupted is
          # worse than one that is. A handled signal goes back to its default.
          previous = IGNORED.to_h { [it, Signal.trap(it) { nil }] }
          FORWARDED.each do |name|
            previous[name] = Signal.trap(name) do
              on_forward.call
              pid = forward_to.call
              stop(pid) if pid
            end
          end
          yield
        ensure
          previous&.each { |name, handler| Signal.trap(name, handler || "DEFAULT") }
        end
      end
    end
  end
end

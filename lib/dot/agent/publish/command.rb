# frozen_string_literal: true

require "tempfile"

module Dot
  module Agent
    module Publish
      # Runs one program as the user, as an argument list: never a shell, so
      # nothing a user typed can become a command. The program keeps dota's
      # process group, so it can ask for a passphrase on the terminal and a
      # Ctrl-C reaches it directly. When a signal reaches dota alone, the
      # program is sent TERM, given a moment, then KILLed, and always waited
      # for: nothing outlives dota.
      class Command
        # @param grace [Numeric] seconds a program gets to exit after TERM before it is killed
        def initialize(grace: 2.0)
          @grace = grace
        end

        # @param argv [Array<String>] the program and its arguments
        # @return [Result]
        # @raise [Missing] when the program is not installed
        # @raise [ConfigError] when it cannot be started
        # @raise [SignalException] when dota is signalled, after the program has been stopped
        def call(*argv)
          Tempfile.create("dot-agent-out") do |out|
            Tempfile.create("dot-agent-err") do |err|
              status = run(argv, out, err)
              Result.new(status:, out: read(out), err: read(err))
            end
          end
        end

        private

        # @return [Numeric]
        attr_reader :grace

        # @param file [IO]
        # @return [String]
        def read(file) = file.tap(&:rewind).read

        # @param argv [Array<String>]
        # @param out [IO]
        # @param err [IO]
        # @return [Process::Status]
        def run(argv, out, err)
          pid = spawn_program(argv, out, err)
          finished = false
          _pid, status = Process.wait2(pid)
          finished = true
          status
        ensure
          stop(pid) unless finished || pid.nil?
        end

        # @param argv [Array<String>]
        # @param out [IO]
        # @param err [IO]
        # @return [Integer] the pid
        # @raise [Missing, ConfigError]
        def spawn_program(argv, out, err)
          Process.spawn(GitEnvironment::UNSET, *argv, in: File::NULL, out:, err:)
        rescue Errno::ENOENT
          raise Missing, argv.first
        rescue SystemCallError => e
          raise ConfigError, "cannot run #{argv.first}: #{e.message}"
        end

        # TERM, a grace period, then KILL, then wait; with signals held so a
        # second one cannot cut this short.
        #
        # @param pid [Integer]
        # @return [void]
        def stop(pid)
          Checkout.shield do
            Process.kill("TERM", pid)
            next if exited_within_grace?(pid)

            Process.kill("KILL", pid)
            Process.wait(pid)
          end
        rescue Errno::ESRCH, Errno::ECHILD
          nil
        end

        # @param pid [Integer]
        # @return [Boolean] whether the program exited, and was reaped, before the grace ran out
        def exited_within_grace?(pid)
          deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + grace
          loop do
            return true if Process.wait(pid, Process::WNOHANG)
            return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

            sleep 0.02
          end
        end
      end
    end
  end
end

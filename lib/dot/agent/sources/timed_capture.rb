# frozen_string_literal: true

require "tempfile"

module Dot
  module Agent
    class Sources
      # Runs a program that is given only so long to answer. It has a process
      # group of its own, so that when its time is up, or dota is interrupted,
      # everything it started is stopped with it. Its output goes to files: a
      # process it left behind cannot hold a pipe open and keep dota waiting.
      class TimedCapture
        # @return [Float] seconds between two looks
        PAUSE = 0.02

        # @return [Float] seconds to exit after TERM, before KILL
        GRACE = 1.0

        # @param seconds [Numeric]
        def initialize(seconds:)
          @seconds = seconds
        end

        # @param environment [Hash{String => String, nil}]
        # @param argv [Array<String>] the command, not through a shell
        # @param options [Hash] for Process.spawn
        # @return [Array(String, String, Process::Status)] stdout, stderr, status
        # @raise [Errno::ETIMEDOUT] when it did not answer in time; it has been stopped then
        # @raise [SystemCallError] when it cannot be started
        def call(environment, *argv, **)
          Tempfile.create("dota-out") do |out|
            Tempfile.create("dota-err") do |err|
              pid = Process.spawn(environment, *argv, in: File::NULL, out:, err:, pgroup: true, **)
              status = attend(pid)
              [File.read(out.path), File.read(err.path), status]
            end
          end
        end

        private

        # @return [Numeric]
        attr_reader :seconds

        # @param pid [Integer]
        # @return [Process::Status]
        # @raise [Errno::ETIMEDOUT]
        def attend(pid)
          status = wait(pid, seconds)
          status || raise(Errno::ETIMEDOUT)
        ensure
          stop(pid) unless status
        end

        # @param pid [Integer]
        # @param limit [Numeric]
        # @return [Process::Status, nil] nil when it is still running
        def wait(pid, limit)
          deadline = now + limit
          loop do
            _pid, status = Process.wait2(pid, Process::WNOHANG)
            return status if status || now > deadline

            sleep(PAUSE)
          end
        end

        # @param pid [Integer] the leader of its group
        # @return [void]
        def stop(pid)
          Process.kill("TERM", -pid)
          gone = wait(pid, GRACE)
          Process.kill("KILL", -pid)
          Process.wait(pid) unless gone
        rescue Errno::ESRCH, Errno::EPERM, Errno::ECHILD
          nil
        end

        # @return [Float]
        def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end

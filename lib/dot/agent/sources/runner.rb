# frozen_string_literal: true

require "English"
require "open3"

module Dot
  module Agent
    class Sources
      # Every process the installer starts goes through here: git, a command
      # source's `install:`, a vendor's installer, an `exists:` probe, the
      # editor. One seam, so a caller can send the children's output somewhere
      # other than this process's own streams. No git in them inherits a
      # repository from the caller: see {GitEnvironment}.
      class Runner
        # @param env [Hash{String => String}] read for PATH
        # @param out [IO, nil] where shelled-out installers write; nil inherits
        #   this process's stdout and stderr, which an interactive installer
        #   such as `curl | sh` expects
        def initialize(env: ENV, out: nil)
          @env = env
          @out = out
        end

        # @param argv [Array<String>] the command, not through a shell
        # @param chdir [String, nil] where to run it
        # @param env [Hash{String => String, nil}] variables to set, or to unset with nil
        # @param seconds [Numeric, nil] how long it may take; nil for as long as it likes
        # @param stdin [String, nil] what it reads, not together with seconds; nothing when nil
        # @return [Array(String, String, Process::Status)] stdout, stderr, status
        # @raise [Errno::ENOENT] when the command is not on PATH
        # @raise [Errno::ETIMEDOUT] when it took longer, and was stopped
        def capture(*argv, chdir: nil, env: {}, seconds: nil, stdin: nil)
          options = { chdir:, stdin_data: stdin }.compact
          environment = GitEnvironment::UNSET.merge(env)
          seconds ? TimedCapture.new(seconds:).call(environment, *argv, **options) : Open3.capture3(environment, *argv, **options)
        end

        # A vendor's command line, run through a shell because it is usually a
        # pipeline and is meant to be one.
        #
        # @param command [String]
        # @param quiet [Boolean] discard everything it prints
        # @return [Process::Status]
        def shell(command, quiet: false)
          system(GitEnvironment::UNSET, "/bin/sh", "-c", command, **redirect(quiet))
          $CHILD_STATUS
        end

        # @param argv [Array<String>] the command, not through a shell, attached to the terminal
        # @return [Boolean] whether it exited 0
        def run(*argv) = system(*argv) || false

        # @return [String] the PATH commands are looked up on
        def path = env.fetch("PATH", "")

        private

        # @return [Hash{String => String}]
        attr_reader :env

        # @return [IO, nil]
        attr_reader :out

        # @param quiet [Boolean]
        # @return [Hash] spawn options
        def redirect(quiet)
          return { out: File::NULL, err: File::NULL } if quiet
          return { out:, err: out } if out

          {}
        end
      end
    end
  end
end

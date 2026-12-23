# frozen_string_literal: true

require "tempfile"

module Dot
  module Agent
    module Checkout
      # Runs `git clone` as the user: their credentials, their SSH agent,
      # their git configuration. dota passes no protocol settings and reads
      # and stores no secret. git runs without a shell, with the repository
      # after `--` so it can never be read as an option.
      #
      # git stays in dota's own process group, so it keeps the terminal for a
      # password or passphrase prompt and a Ctrl-C reaches it directly. When
      # a signal reaches dota alone, git is sent TERM, given a moment to
      # exit, then KILLed, and always waited for: no git outlives dota.
      class Git
        # @param grace [Numeric] seconds git gets to exit after TERM before it is killed
        def initialize(grace: 2.0)
          @grace = grace
        end

        # @param repository [Repository]
        # @param into [String] an existing empty directory
        # @param branch [String, nil] the branch to check out; nil for the repository's default
        # @return [void]
        # @raise [ConfigError] when git cannot be run or the clone fails
        # @raise [SignalException] when dota is signalled, after git has been stopped
        def clone(repository, into:, branch: nil)
          Tempfile.create("dot-agent-git") do |log|
            status = run(["git", "clone", "--quiet", *(["--branch", branch] if branch), "--", repository.location, into], log)
            next if status.success?

            log.rewind
            raise ConfigError, failure(repository, status, log.read)
          end
        end

        private

        # @return [Numeric]
        attr_reader :grace

        # @param argv [Array<String>]
        # @param log [IO] receives git's STDERR
        # @return [Process::Status]
        def run(argv, log)
          pid = spawn_git(argv, log)
          finished = false
          _pid, status = Process.wait2(pid)
          finished = true
          status
        ensure
          stop(pid) unless finished || pid.nil?
        end

        # @param argv [Array<String>]
        # @param log [IO]
        # @return [Integer] git's pid
        # @raise [ConfigError] when git is missing or cannot be started
        def spawn_git(argv, log)
          Process.spawn(GitEnvironment::UNSET, *argv, in: File::NULL, out: File::NULL, err: log)
        rescue Errno::ENOENT
          raise ConfigError, "git is not on PATH; clone copies the profile with git"
        rescue SystemCallError => e
          raise ConfigError, "cannot run git: #{e.message}"
        end

        # TERM, a grace period, then KILL, then wait; with signals held so
        # a second one cannot cut this short.
        #
        # @param pid [Integer]
        # @return [void]
        def stop(pid)
          Shield.hold do
            Process.kill("TERM", pid)
            next if exited_within_grace?(pid)

            Process.kill("KILL", pid)
            Process.wait(pid)
          end
        rescue Errno::ESRCH, Errno::ECHILD
          nil
        end

        # @param pid [Integer]
        # @return [Boolean] whether git exited, and was reaped, before the grace ran out
        def exited_within_grace?(pid)
          deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + grace
          loop do
            return true if Process.wait(pid, Process::WNOHANG)
            return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline

            sleep 0.02
          end
        end

        # @param repository [Repository]
        # @param status [Process::Status]
        # @param text [String] what git printed on STDERR
        # @return [String]
        def failure(repository, status, text)
          how = status.exitstatus ? "exit #{status.exitstatus}" : "killed by signal #{status.termsig}"
          detail = Repository.redact(text.strip)
          "git clone of #{repository.display} failed (#{how})#{": #{detail}" unless detail.empty?}"
        end
      end
    end
  end
end

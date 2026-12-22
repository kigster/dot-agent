# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    # The profile as a git repository: what is not committed, what `origin`
    # does not have, and the three ways to change that (commit, push, pull).
    # `dota local commit`, `push` and `pull` use it, and so does {ProfileSync}
    # after an install. git runs as the user, as an argument list, never
    # through a shell. A failure becomes a {ConfigError} that names the
    # command to run by hand, with credentials masked.
    #
    # @example
    #   git = Dot::Agent::ProfileGit.new(directory: paths.profile)
    #   git.commit if git.changed?
    #   git.push if git.origin? && git.unpushed?
    class ProfileGit
      # @return [String] the commit message when none is given
      MESSAGE = "Update my dot-agent profile"

      # @param directory [String] the profile
      # @param runner [Sources::Runner] runs git
      def initialize(directory:, runner: Sources::Runner.new)
        @directory = directory
        @runner = runner
      end

      # @return [Boolean] whether the profile is the root of a repository; one that
      #   merely sits inside another repository is not, and git must not touch that one
      def repository? = File.exist?(File.join(directory, ".git"))

      # @return [Array<String>] one `git status --short` line per path a commit would take
      # @raise [ConfigError] when git cannot tell
      def changes
        out, = expect!(git("--no-optional-locks", "status", "--short", "--untracked-files=all"), "read the status of")
        out.lines(chomp: true)
      end

      # @return [Boolean] whether the working tree differs from the last commit
      # @raise [ConfigError] when git cannot tell
      def changed? = changes.any?

      # @return [Boolean] whether `origin` is set
      def origin? = git("remote", "get-url", "origin").last.success?

      # @return [Boolean] whether HEAD holds commits its upstream does not, as of the last push
      #   or pull; true when there is no upstream yet, false when there is no commit
      def unpushed?
        return false unless head

        out, _err, status = git("rev-list", "--count", "@{upstream}..HEAD")
        !status.success? || out.to_i.positive?
      end

      # @return [String, nil] the commit HEAD names; nil before the first one
      def head
        out, _err, status = git("rev-parse", "--verify", "--quiet", "HEAD")
        out.strip if status.success?
      end

      # Commits everything in the working tree.
      #
      # @param message [String]
      # @return [void]
      # @raise [ConfigError] when a merge is unresolved, or git cannot stage or commit
      def commit(message: MESSAGE)
        refuse_conflicts!
        retry_with = command(:commit, message:)
        expect!(git("add", "--all"), "commit", retry_with:)
        expect!(git("-c", "user.useConfigOnly=true", "commit", "--quiet", "-m", message), "commit", retry_with:)
      end

      # @return [void]
      # @raise [ConfigError] when git cannot push
      def push
        result = git("push", "--quiet", "-u", "origin", "HEAD")
        behind = result[1].include?("[rejected]")
        expect!(result, "push", retry_with: behind ? "#{reconcile} && #{command(:push)}" : command(:push))
      end

      # Moves the branch forward to `origin`'s, or fails: it never merges,
      # and never rebases, whatever git's configuration says.
      #
      # @return [void]
      # @raise [ConfigError] when no branch is checked out, or it cannot be fast-forwarded
      def pull
        result = git("pull", "--quiet", "--no-rebase", "--ff-only", "origin", branch)
        diverged = result[1].match?(/fast-forward/i)
        expect!(result, "pull", retry_with: diverged ? reconcile : command(:pull))
      end

      # @param step [Symbol] :commit, :push or :pull
      # @param message [String] for :commit
      # @return [String] the step as a person would type it
      def command(step, message: MESSAGE)
        git = "git -C #{directory.shellescape}"
        case step
        when :commit then "#{git} add --all && #{git} commit -m #{message.shellescape}"
        when :push then "#{git} push -u origin HEAD"
        when :pull then "#{git} pull --ff-only origin #{branch.shellescape}"
        end
      end

      private

      # @return [String]
      attr_reader :directory

      # @return [Sources::Runner]
      attr_reader :runner

      # @overload git(*arguments)
      #   @param arguments [Array<String>] everything after `git -C <profile>`
      # @return [Array(String, String, Process::Status)]
      # @raise [ConfigError] when git is not installed
      def git(*)
        runner.capture("git", "-C", directory, *)
      rescue Errno::ENOENT
        raise ConfigError, "git is not on PATH; a profile is a git repository"
      end

      # @return [String] the checked-out branch
      # @raise [ConfigError] on a detached HEAD
      def branch
        out, _err, status = git("symbolic-ref", "--quiet", "--short", "HEAD")
        return out.strip if status.success?

        raise ConfigError, "your profile has no branch checked out; run `git -C #{directory.shellescape} switch BRANCH` first"
      end

      # @return [String] the command that puts local commits on top of `origin`'s
      def reconcile = "git -C #{directory.shellescape} pull --rebase origin #{branch.shellescape}"

      # `git add --all` would mark a conflicted file as resolved, markers included.
      #
      # @return [void]
      # @raise [ConfigError] when the index holds unmerged paths
      def refuse_conflicts!
        out, = expect!(git("diff", "--name-only", "--diff-filter=U"), "read the status of")
        return if out.empty?

        raise ConfigError, "your profile has unresolved merge conflicts: #{out.split("\n").join(", ")}; resolve them first"
      end

      # @param result [Array(String, String, Process::Status)]
      # @param what [String] what git was asked to do to the profile
      # @param retry_with [String, nil] the command to run by hand
      # @return [Array(String, String, Process::Status)] result, when git succeeded
      # @raise [ConfigError] with what git printed, when it failed
      def expect!(result, what, retry_with: nil)
        out, err, status = result
        return result if status.success?

        detail = Checkout.redact((err.strip.empty? ? out : err).strip)
        raise ConfigError, "git could not #{what} your profile: #{detail}#{"\nto retry: #{retry_with}" if retry_with}"
      end
    end
  end
end

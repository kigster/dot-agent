# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    # After an install, keeps the profile's repository from drifting away
    # from what was installed: when its working tree has changes, or it holds
    # commits `origin` does not, it offers to commit them
    # (`Update my dot-agent profile`) and push. At a terminal it asks; `-y`
    # accepts; a dry run, or a run with nobody at a terminal, prints the
    # commands and runs none.
    class ProfileSync
      # @return [String] the commit message
      MESSAGE = "Update my dot-agent profile"

      # @return [Integer] how many changed paths are listed before the question; the rest are counted
      SHOWN = 20

      # @param paths [Paths] `profile` is the repository
      # @param reporter [Reporter]
      # @param prompt [#yes?, nil] asks at a terminal; nil when there is none
      # @param runner [Sources::Runner] runs git
      def initialize(paths:, reporter:, prompt:, runner: Sources::Runner.new)
        @paths = paths
        @reporter = reporter
        @prompt = prompt
        @runner = runner
      end

      # @param yes [Boolean] commit and push without asking
      # @param dry_run [Boolean] print the commands only
      # @return [void]
      # @raise [ConfigError] when the commit or the push that was accepted fails
      def call(yes: false, dry_run: false)
        return unless File.exist?(File.join(directory, ".git"))

        changed = changed?
        steps = [(:commit if changed), (:push if origin? && (changed || unpushed?))].compact
        return if steps.empty?

        reporter.say
        reporter.note("your profile #{changed ? "has changes that are not committed" : "has commits that are not pushed"}")
        show_status if changed
        return print_commands(steps) if dry_run || !(yes || prompt)
        return print_commands(steps) unless yes || asked { prompt.yes?(question(steps), default: true) }

        commit if steps.include?(:commit)
        push if steps.include?(:push)
      end

      private

      # @return [Paths]
      attr_reader :paths

      # @return [Reporter]
      attr_reader :reporter

      # @return [#yes?, nil]
      attr_reader :prompt

      # @return [Sources::Runner]
      attr_reader :runner

      # @return [String]
      def directory = paths.profile

      # @overload git(*arguments)
      #   @param arguments [Array<String>] everything after `git -C <profile>`
      # @return [Array(String, String, Process::Status)]
      def git(*) = runner.capture("git", "-C", directory, *)

      # @return [Boolean] whether the working tree differs from the last commit
      def changed?
        out, _err, status = git("--no-optional-locks", "status", "--porcelain")
        status.success? && !out.strip.empty?
      end

      # Shows what a commit would take, before anyone is asked to make it.
      #
      # @return [void]
      def show_status
        lines = git("--no-optional-locks", "status", "--short", "--untracked-files=all").first.lines(chomp: true)
        lines.first(SHOWN).each { reporter.say("    #{it}") }
        reporter.say("    ... and #{lines.size - SHOWN} more") if lines.size > SHOWN
      end

      # @return [Boolean] whether `origin` is set
      def origin? = git("remote", "get-url", "origin").last.success?

      # @return [Boolean] whether HEAD holds commits its upstream does not; true when there is no upstream yet
      def unpushed?
        return false unless git("rev-parse", "--verify", "--quiet", "HEAD").last.success?

        out, _err, status = git("rev-list", "--count", "@{upstream}..HEAD")
        !status.success? || out.to_i.positive?
      end

      # @param steps [Array<Symbol>]
      # @return [String]
      def question(steps)
        steps == [:push] ? "Push your profile to origin?" : "Commit your profile as #{MESSAGE.inspect}#{" and push it to origin" if steps.include?(:push)}?"
      end

      # @param steps [Array<Symbol>]
      # @return [void]
      def print_commands(steps)
        reporter.note("to keep it, run:")
        steps.each { reporter.say("    #{command(it)}") }
      end

      # @param step [Symbol]
      # @return [String] the step as a person would type it
      def command(step)
        dir = directory.shellescape
        return "git -C #{dir} add --all && git -C #{dir} commit -m #{MESSAGE.shellescape}" if step == :commit

        "git -C #{dir} push -u origin HEAD"
      end

      # @return [void]
      # @raise [ConfigError]
      def commit
        check(git("add", "--all"), :commit)
        check(git("-c", "user.useConfigOnly=true", "commit", "--quiet", "-m", MESSAGE), :commit)
        reporter.ok("committed your profile as #{MESSAGE.inspect}")
      end

      # @return [void]
      # @raise [ConfigError]
      def push
        check(git("push", "--quiet", "-u", "origin", "HEAD"), :push)
        reporter.ok("pushed your profile to origin")
      end

      # @param result [Array(String, String, Process::Status)]
      # @param step [Symbol]
      # @return [void]
      # @raise [ConfigError] naming the command to run instead
      def check(result, step)
        out, err, status = result
        return if status.success?

        detail = Checkout.redact((err.strip.empty? ? out : err).strip)
        raise ConfigError, "the install finished, but git could not #{step} your profile: #{detail}\nto retry: #{command(step)}"
      end

      # @yield the question
      # @return [Object] the answer
      # @raise [Interrupt] when the person cancels
      def asked
        yield
      rescue ::TTY::Reader::InputInterrupt, EOFError
        raise Interrupt
      end
    end
  end
end

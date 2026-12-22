# frozen_string_literal: true

module Dot
  module Agent
    # After an install, keeps the profile's repository from drifting away
    # from what was installed: when its working tree has changes, or it holds
    # commits `origin` does not, it offers to commit them
    # (`Update my dot-agent profile`) and push. At a terminal it asks; `-y`
    # accepts; a dry run, or a run with nobody at a terminal, prints the
    # commands and runs none.
    class ProfileSync
      # @return [Integer] how many changed paths are listed before the question; the rest are counted
      SHOWN = 20

      # @param paths [Paths] `profile` is the repository
      # @param reporter [Reporter]
      # @param prompt [#yes?, nil] asks at a terminal; nil when there is none
      # @param runner [Sources::Runner] runs git
      def initialize(paths:, reporter:, prompt:, runner: Sources.runner)
        @git = ProfileGit.new(directory: paths.profile, runner:)
        @reporter = reporter
        @prompt = prompt
      end

      # @param yes [Boolean] commit and push without asking
      # @param dry_run [Boolean] print the commands only
      # @return [void]
      # @raise [ConfigError] when the commit or the push that was accepted fails
      def call(yes: false, dry_run: false)
        return unless git.repository?

        changes = read_changes
        return if changes.nil?

        steps = [(:commit if changes.any?), (:push if git.origin? && (changes.any? || git.unpushed?))].compact
        return if steps.empty?

        reporter.say
        reporter.note("your profile #{changes.any? ? "has changes that are not committed" : "has commits that are not pushed"}")
        show(changes)
        reporter.note("origin is #{git.destination}") if steps.include?(:push)
        return print_commands(steps) if dry_run || !(yes || prompt)
        return print_commands(steps) unless yes || asked { prompt.yes?(question(steps), default: true) }

        run(steps)
      end

      private

      # @return [ProfileGit]
      attr_reader :git

      # @return [Reporter]
      attr_reader :reporter

      # @return [#yes?, nil]
      attr_reader :prompt

      # The install has succeeded by now, so a profile git cannot read is
      # said and does not turn that into a failure.
      #
      # @return [Array<String>, nil] a status line per path that is not committed; nil when git cannot tell
      def read_changes
        git.changes
      rescue ConfigError => e
        reporter.warn(e.message)
        nil
      end

      # Shows what a commit would take, before anyone is asked to make it.
      #
      # @param changes [Array<String>]
      # @return [void]
      def show(changes)
        changes.first(SHOWN).each { reporter.say("    #{it}") }
        reporter.say("    ... and #{changes.size - SHOWN} more") if changes.size > SHOWN
      end

      # @param steps [Array<Symbol>]
      # @return [void]
      # @raise [ConfigError] naming the command to run instead
      def run(steps)
        if steps.include?(:commit)
          git.commit
          reporter.ok("committed your profile as #{ProfileGit::MESSAGE.inspect}")
        end
        return unless steps.include?(:push)

        git.push
        reporter.ok("pushed your profile to origin (#{git.destination})")
      rescue ConfigError => e
        raise ConfigError, "your files are installed, but #{e.message}"
      end

      # @param steps [Array<Symbol>]
      # @return [String]
      def question(steps)
        steps == [:push] ? "Push your profile to origin?" : "Commit your profile as #{ProfileGit::MESSAGE.inspect}#{" and push it to origin" if steps.include?(:push)}?"
      end

      # @param steps [Array<Symbol>]
      # @return [void]
      def print_commands(steps)
        reporter.note("to keep it, run:")
        steps.each { reporter.say("    #{git.command(it)}") }
      end

      # @yield the question
      # @return [Boolean] the answer; no when the input ended, since nobody agreed
      # @raise [Interrupt] when the person cancels
      def asked
        yield
      rescue ::TTY::Reader::InputInterrupt
        raise Interrupt
      rescue EOFError
        reporter.warn("the input ended before you answered")
        false
      end
    end
  end
end

# frozen_string_literal: true

module Dot
  module Agent
    # After an install, keeps the profile's repository from drifting away
    # from what was installed: when its working tree has changes, or it holds
    # commits `origin` does not, it offers to commit them
    # (`Update my dot-agent profile`) and push. At a terminal it asks; `-y`
    # accepts; a dry run, or a run with nobody at a terminal, prints the
    # commands and runs none. It never offers to push commits `origin`
    # dropped.
    class ProfileSync
      # @return [Integer] how many changed paths are listed before the question; the rest are counted
      SHOWN = 20

      # @param paths [Paths] `profile` is the repository
      # @param reporter [Reporter]
      # @param prompt [#yes?, nil] asks at a terminal; nil when there is none
      # @param runner [Sources::Runner] runs git
      # @param finished [String] what is done before this, said when the commit or the push fails
      def initialize(paths:, reporter:, prompt:, runner: Sources.runner, finished: "your files are installed")
        @git = ProfileGit.new(directory: paths.profile, runner:)
        @profile = paths.profile
        @flag = paths.default_profile? ? "" : " --profile #{paths.profile.shellescape}"
        @suspects = Suspects.new(paths:, reporter:)
        @reporter = reporter
        @prompt = prompt
        @finished = finished
        @only = []
      end

      # @param yes [Boolean] commit and push without asking
      # @param dry_run [Boolean] print the commands only
      # @param only [Array<String>, nil] offer to commit no more than these paths, relative to the profile,
      #   and nothing when none of them changed; nil for everything
      # @return [void]
      # @raise [ConfigError] when the commit or the push that was accepted fails
      def call(yes: false, dry_run: false, only: nil)
        # An empty list is nothing, and to git no path is every path.
        return if only&.empty? || !git.repository?

        SharedFiles.sweep(profile) unless dry_run
        @only = only.to_a
        changes = read_changes
        return if changes.nil? || (only && changes.empty?)

        steps = [(:commit if changes.any?), (:push if git.origin? && (changes.any? || git.unpushed?))].compact
        return if steps.empty?

        reporter.say
        reporter.note("your profile #{changes.any? ? "has changes that are not committed" : "has commits that are not pushed"}")
        show(changes)
        steps -= [:push] if steps.include?(:push) && dropped?
        return if steps.empty?

        reporter.note("origin is #{git.destination}") if steps.include?(:push)
        return refuse(steps) if suspicious?(steps)
        return print_commands(steps) if dry_run || !(yes || prompt)
        return print_commands(steps) unless yes || asked { prompt.yes?(question(steps), default: true) }

        run(steps)
      end

      private

      # @return [ProfileGit]
      attr_reader :git

      # @return [String] the profile directory
      attr_reader :profile

      # @return [Suspects]
      attr_reader :suspects

      # @return [String] what a `dota` command needs to work on this profile
      attr_reader :flag

      # @return [Reporter]
      attr_reader :reporter

      # @return [#yes?, nil]
      attr_reader :prompt

      # @return [String] what is done by now, for an error
      attr_reader :finished

      # @return [Array<String>] the paths a commit is limited to; none for everything
      attr_reader :only

      # The run before this has succeeded by now, so a profile git cannot read is
      # said and does not turn that into a failure.
      #
      # @return [Array<String>, nil] a status line per path that is not committed; nil when git cannot tell
      def read_changes
        git.changes(*only)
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
      # @return [Boolean] whether what would be committed or pushed looks like it holds a secret; each is named
      # @raise [ConfigError] when git cannot tell
      def suspicious?(steps)
        [(suspects.in_changes?(git, *only) if steps.include?(:commit)), (suspects.in_unpushed?(git) if steps.include?(:push))].any?
      rescue ConfigError => e
        raise ConfigError, "#{finished}, but #{e.message}"
      end

      # What origin dropped stays off it unless a person sends it by hand,
      # and `-y` was not said about that either. Judged from what git saw of
      # origin last, without asking it; the push asks again.
      #
      # @return [Boolean] whether a push would send origin commits it dropped; each is named
      # @raise [ConfigError] when git cannot tell
      def dropped?
        git.refuse_republishing!(git.tracked)
        false
      rescue ProfileGit::Dropped => e
        reporter.warn(e.message)
        reporter.warn("so your profile was not pushed, and `-y` does not change that")
        true
      rescue ConfigError => e
        raise ConfigError, "#{finished}, but #{e.message}"
      end

      # A person decides about something that looks like a secret with the file
      # open, not by pressing Enter, and `-y` was not said about it either.
      #
      # @param steps [Array<Symbol>]
      # @return [void]
      def refuse(steps)
        reporter.warn("so nothing was committed or pushed, and `-y` does not change that. Take out what is secret; when nothing is, run " \
                      "#{steps.map { "`dota local #{it}#{flag}`" }.join(", then ")}")
      end

      # @param steps [Array<Symbol>]
      # @return [void]
      # @raise [ConfigError] naming the command to run instead
      def run(steps)
        if steps.include?(:commit)
          git.commit(only:)
          reporter.ok("committed your profile as #{ProfileGit::MESSAGE.inspect}")
        end
        return unless steps.include?(:push)

        git.push
        reporter.ok("pushed your profile to origin (#{git.destination})")
      rescue ConfigError => e
        raise ConfigError, "#{finished}, but #{e.message}"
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
        steps.each { reporter.say("    #{git.command(it, only:)}") }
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

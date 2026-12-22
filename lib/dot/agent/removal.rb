# frozen_string_literal: true

require "tty-prompt"

module Dot
  module Agent
    # Takes what `dota` installed off this machine: the files it copied into
    # ~/.agents, the links it made, and the local profile. The opposite of
    # `install`, and just as careful: the {InstallRecord} says what is dota's,
    # and only what still matches the record is deleted. An edited file, a file
    # somebody added and a repointed link stay and are reported.
    #
    # It refuses while the profile holds work its remote does not, since it
    # deletes the only local copy, and it asks the remote itself. The profile goes last, so a run that stops half
    # way can be run again. The profile's remote repository, the coding agents, the executables and the work directory are
    # never touched.
    #
    # @example
    #   Dot::Agent::Removal.new(paths:, reporter:, prompt: TTY::Prompt.new).call(dry_run: true)
    class Removal
      # @param paths [Paths]
      # @param reporter [Reporter]
      # @param prompt [#yes?, nil] asks at a terminal; nil when there is none
      # @param runner [Sources::Runner] runs git
      def initialize(paths:, reporter:, prompt:, runner: Sources::Runner.new)
        @paths = paths
        @reporter = reporter
        @prompt = prompt
        @profile = Profile.new(paths:, reporter:, runner:)
      end

      # @param yes [Boolean] remove without asking
      # @param dry_run [Boolean] list what would be removed, change nothing
      # @return [void]
      # @raise [UsageError] when there is nobody to ask and yes is off
      # @raise [ConfigError] when there is no profile, it holds work its remote does not, or its
      #   record is not one dota wrote; nothing has been removed then
      # @raise [Error] when something could not be deleted; the profile is still there then
      # @raise [Interrupt] when the question is cancelled
      def call(yes: false, dry_run: false)
        return profile.finish(dry_run:) if profile.half_removed?
        raise UsageError, "nobody is at a terminal to confirm; pass -y to remove without asking, or -n to only look" unless yes || dry_run || prompt

        backups = profile.check!(offline: dry_run)
        plan = Plan.new(record: InstallRecord.load(paths), backups:, paths:, reporter:)
        plan.show(profile)
        return reporter.note("dry run: nothing was removed, and origin was not asked whether it still has your commits") if dry_run
        return reporter.note("nothing was removed") unless yes || confirmed?

        remove(plan)
      end

      private

      # @return [Paths]
      attr_reader :paths

      # @return [Reporter]
      attr_reader :reporter

      # @return [#yes?, nil]
      attr_reader :prompt

      # @return [Profile]
      attr_reader :profile

      # The profile is checked again: the question may have waited for hours.
      #
      # @param plan [Plan]
      # @return [void]
      def remove(plan)
        unseen = profile.check! - plan.backups
        raise ConfigError, "nothing was removed: #{unseen.join(", ")} was made since the list was shown; run it again" if unseen.any?

        Eraser.new(plan:, paths:, reporter:).call
        profile.delete
        reporter.note("#{paths.work} holds the fetched sources and is left; nothing needs it any more") if File.directory?(paths.work)
      end

      # @return [Boolean]
      # @raise [Interrupt] when the person cancels
      def confirmed?
        prompt.yes?("Remove all of this?", default: false)
      rescue ::TTY::Reader::InputInterrupt, EOFError
        raise Interrupt
      end
    end
  end
end

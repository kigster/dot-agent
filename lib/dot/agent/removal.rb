# frozen_string_literal: true

require "tty-prompt"

module Dot
  module Agent
    # Takes what `dota` installed off this machine: the files it copied into
    # ~/.agents, the links it made, the hooks it put into the agents' settings, and the local profile. The opposite of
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
      def initialize(paths:, reporter:, prompt:, runner: Sources.runner)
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

        if profile.set_aside?
          profile.put_back(dry_run:)
          return if dry_run
        end
        seen = profile.check!(offline: dry_run)
        plan = Plan.new(record: Copier.installed(paths), backups: seen.backups.map { File.join(profile.path, it) }, paths:, reporter:)
        plan.show(profile)
        return reporter.note("dry run: nothing was removed, and origin was not asked whether it has your commits and tags") if dry_run
        return reporter.note("nothing was removed") unless yes || confirmed?

        remove(plan, seen)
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
      # @param seen [SavedWork::Found]
      # @return [void]
      def remove(plan, seen)
        now = profile.check!
        profile.unchanged!(seen.with(tags: now.tags), now)
        unless Copier.installed(paths).rows == plan.recorded
          raise ConfigError, "nothing was removed: `dota install` ran since the list was shown; run it again"
        end

        plan.hooks.unchanged!

        profile.delete(now) do
          plan.hooks.remove
          Eraser.new(plan:, paths:, reporter:).call
          Copier.forget_unfinished(paths)
        end
        report_work if File.directory?(paths.work)
      end

      # What `purge` moved aside is there too, and nothing else has it.
      #
      # @return [void]
      def report_work
        backups = File.join(paths.work, Purge::Backup::FOLDER)
        left = File.exist?(backups) ? "; your own skills are in #{backups}, so look there before you delete it" : "; nothing needs it any more"
        reporter.note("#{paths.work} holds the fetched sources and is left#{left}")
      end

      # @return [Boolean] the answer; no when the input ended, since nobody agreed
      # @raise [Interrupt] when the person cancels
      def confirmed?
        prompt.yes?("Remove all of this?", default: false)
      rescue ::TTY::Reader::InputInterrupt
        raise Interrupt
      rescue EOFError
        reporter.warn("the input ended before you answered")
        false
      end
    end
  end
end

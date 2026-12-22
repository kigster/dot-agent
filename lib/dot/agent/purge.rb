# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    # Takes the skills and plugins dota did NOT install off this machine, for
    # the agents the configuration names and for ~/.agents, which they share. It
    # is the only thing in dota that deletes what somebody else put there, so:
    #
    # - it looks only where people put skills and plugins ({AgentHomes}), and at nothing it does not recognise;
    # - it needs `reset`, and a yes at a terminal for each agent, after a list of everything that would go;
    # - every question is asked, and with `backup` everything is copied and compared, before the first deletion;
    # - a link is removed as a link, and an item that changed since it was listed stays;
    # - what an agent's own installer added goes only through that agent's command line ({Marketplace}).
    #
    # @example
    #   Dot::Agent::Purge.new(paths:, reporter:, prompt: nil).call(reset: true, backup: true)
    class Purge
      # @return [String] what a run without the flag says
      EXPLANATION = "nothing was changed. This removes skills and plugins that dota did not install, and " \
                    "--reset-my-environment is the only way to make dota remove or move anything it did not install. " \
                    "Run `dota local gather` first to keep them in your profile, `dota local purge -n` to see what would go, " \
                    "or pass --reset-my-environment, with --backup to move them aside; without it they are deleted for good"

      # @param paths [Paths]
      # @param reporter [Reporter]
      # @param prompt [#yes?, nil] asks at a terminal; nil when there is none
      # @param runner [Sources::Runner] runs the agents' command lines, found on its PATH
      def initialize(paths:, reporter:, prompt:, runner: Sources.runner)
        @paths = paths
        @reporter = reporter
        @prompt = prompt
        @runner = runner
      end

      # @param reset [Boolean] whether --reset-my-environment was given
      # @param backup [Boolean] keep a copy of everything, and a list for reinstalling marketplace plugins
      # @param dry_run [Boolean] list what would go; needs neither reset nor a terminal
      # @return [void]
      # @raise [UsageError] without reset, or without anybody to ask; nothing has been looked at then
      # @raise [ConfigError] when there is no valid configuration, or the install record is not one dota wrote
      # @raise [Error] when a backup failed, and nothing was deleted
      # @raise [Incomplete] at the end, when something could not be removed
      # @raise [Interrupt] when a question is cancelled; nothing was deleted
      def call(reset: false, backup: false, dry_run: false)
        raise UsageError, EXPLANATION unless reset || dry_run
        raise UsageError, "nobody is at a terminal to confirm; purge never runs unattended. Pass -n to only look" unless prompt || dry_run

        found = plans
        return preview(found) if dry_run

        chosen = found.select { confirmed?(it, backup:) }
        return reporter.note("nothing was removed") if chosen.empty?

        saved = Backup.create(paths:, plans: chosen) if backup
        reporter.ok("everything to be removed is copied to #{label.tilde(saved.directory)}") if saved
        failed = Eraser.new(record: InstallRecord.load(paths), reporter:, label:).call(chosen)
        finish(failed + found.flat_map(&:unread).map { label.tilde(it) }, saved)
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

      # @return [Sources::Labels]
      def label = Sources::Labels.new(work: paths.work, home: paths.home)

      # @return [Array<Plan>] one for each agent to look at, ~/.agents last
      # @raise [ConfigError]
      def plans
        homes = AgentHomes.new(paths)
        record = InstallRecord.load(paths)
        reporter.warn("dota has no record of installing anything here, so everything counts as not installed by dota") if record.rows.empty?
        declared(homes).map { Plan.new(home: it, homes:, record:, marketplace: Marketplace.for(it, paths:, runner:)) }
      end

      # @param homes [AgentHomes]
      # @return [Array<AgentHomes::Home>]
      # @raise [ConfigError]
      def declared(homes)
        ConfigurationCheck.call(paths:, reporter:)
        names = Sources.validate_file(paths.config_file).known_agents
        unknown = names.reject { homes.named(it) }
        reporter.warn("#{unknown.join(", ")}: dota does not know where it keeps skills and plugins, so it is not looked at") if unknown.any?
        known = (names - unknown).uniq.map { homes.named(it) }
        return [*known, homes.shared] if known.any?

        reporter.note("your configuration names no agent under `agents:` whose folders dota knows")
        []
      end

      # @param found [Array<Plan>]
      # @return [void]
      def preview(found)
        found.each { show(it) }
        reporter.note("dry run: nothing was removed. To remove what is listed, pass --reset-my-environment at a terminal, " \
                      "with --backup to keep a copy; without it, it is gone for good")
      end

      # @param plan [Plan]
      # @return [void]
      def show(plan) = Listing.new(reporter:, label:).call(plan)

      # @param plan [Plan]
      # @param backup [Boolean] whether a copy is kept; the question says what a yes does
      # @return [Boolean]
      # @raise [Interrupt] when the person cancels
      def confirmed?(plan, backup:)
        show(plan)
        return false if plan.empty?

        reporter.warn("#{plan.name}: a backup keeps no marketplace plugin, only the command to install it again") if backup && plan.plugins.any?
        what = backup ? "Move to a backup" : "Delete for good, with no backup,"
        prompt.yes?("#{what} what is listed (#{plan.size}) from #{plan.title}?", default: false)
      rescue ::TTY::Reader::InputInterrupt, EOFError
        raise Interrupt
      end

      # @param failed [Array<String>]
      # @param saved [Backup, nil]
      # @return [void]
      # @raise [Incomplete]
      def finish(failed, saved)
        if saved
          reporter.note("to put it back, run this; it writes over nothing, so move a skill of the same name away first:")
          reporter.say("    sh #{File.join(saved.directory, Backup::RESTORE).shellescape}")
        end
        reporter.note("`dota install` puts back what your configuration lists")
        raise Incomplete, failed if failed.any?
      end
    end
  end
end

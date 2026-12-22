# frozen_string_literal: true

module Dot
  module Agent
    class Hooks
      # One run of `dota hooks`: chooses the agents, works out every file
      # first, and only then writes, so a file that cannot be merged into
      # stops the run before any other is touched.
      class Installation
        # @return [String] what a PreToolUse hook changes for every tool call in Amp
        AMP_ANSWERS = "amp: a plugin with a PreToolUse hook has to answer every tool call, so a call no hook blocks is answered `allow`; " \
                      "Amp does not say whether that skips a question it would have asked you"

        # @param paths [Paths]
        # @param reporter [Reporter]
        # @param configuration [Sources::Configuration]
        # @param typescript [Boolean]
        # @param dry_run [Boolean]
        def initialize(paths:, reporter:, configuration:, typescript:, dry_run:)
          @paths = paths
          @reporter = reporter
          @configuration = configuration
          @typescript = typescript
          @dry_run = dry_run
          @record = Record.load(paths.hooks_record)
          @targets = Target.all(paths)
        end

        # @param names [Array<String>] the agents to do; all of them when empty
        # @return [void]
        # @raise [ConfigError]
        def call(names)
          chosen = choose(names)
          reporter.note("the configuration has no hooks") if configuration.hooks.empty?
          entries = Scripts.new(paths.profile).resolve(configuration.hooks)
          changes = chosen.filter_map { change(it, entries, chosen) }
          changes += abandoned if names.empty?
          Changes.new(record:, reporter:, dry_run:).apply(changes)
          Reminders.new(reporter:, targets:).call(chosen, changes)
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [Sources::Configuration]
        attr_reader :configuration

        # @return [Boolean]
        attr_reader :typescript

        # @return [Boolean]
        attr_reader :dry_run

        # @return [Record]
        attr_reader :record

        # @return [Hash{String => Target}]
        attr_reader :targets

        # @param names [Array<String>]
        # @return [Array<String>]
        # @raise [ConfigError] for a name the configuration does not list
        def choose(names)
          known = configuration.known_agents
          unknown = names - known
          raise ConfigError, "not listed under agents: #{unknown.join(", ")}" if unknown.any?

          reporter.note("the configuration lists no agents") if known.empty?
          names.empty? ? known : names.uniq
        end

        # @param name [String]
        # @param entries [Array<Entry>]
        # @param chosen [Array<String>]
        # @return [Change, nil] nil when nothing is done for that agent
        def change(name, entries, chosen)
          target = targets[name]
          return skip("#{name}: dota knows no way to give it hooks") unless target
          return skip(without_typescript(target)) if target.plugin? && !typescript

          entries = beyond_claude(target.dialect, entries, chosen) if name == "grok"
          kept, notes = target.dialect.translate(entries)
          notes.each { reporter.warn("#{name}: #{it}") }
          reporter.note(AMP_ANSWERS) if name == "amp" && kept.any? { it.event == "PreToolUse" }
          destination(target).plan(target.plugin? ? plugin(target).render(kept) : kept)
        end

        # @param line [String]
        # @return [nil]
        def skip(line)
          reporter.warn(line)
          nil
        end

        # @param target [Target]
        # @return [String]
        def without_typescript(target)
          stays = "; the plugin generated earlier stays as it is" if record.claim(target.path)
          "#{target.name}: it runs plugins, not hooks; --typescript generates one#{stays}"
        end

        # Grok runs the hooks in ~/.claude/settings.json by itself, so a copy
        # in its own directory would say the same twice. What it will not do
        # with them has to be said all the same, and what Claude Code does not
        # get, Grok gets from dota.
        #
        # @param dialect [Dialect] Grok's
        # @param entries [Array<Entry>]
        # @param chosen [Array<String>]
        # @return [Array<Entry>] the ones Grok needs in its own file
        def beyond_claude(dialect, entries, chosen)
          read, own = entries.partition { with_claude?(it, chosen) }
          return entries if read.empty?

          reporter.note("grok: it reads the hooks in Claude Code's settings.json by itself, so it needs no copy of them")
          dialect.overheard(read).each { reporter.warn("grok: #{it}") }
          own
        end

        # @param entry [Entry]
        # @param chosen [Array<String>]
        # @return [Boolean] whether it is in the file Grok reads, or this run puts it there
        def with_claude?(entry, chosen)
          claude = targets["claude"]
          return false unless claude.path == File.join(paths.home, ".claude", "settings.json")

          theirs = claude.dialect.translate([entry]).first.first
          return false if theirs.nil?

          chosen.include?("claude") || record.claim(claude.path)&.entries.to_a.include?(theirs)
        end

        # @param target [Target]
        # @return [Destination]
        def destination(target)
          (target.plugin? ? PluginFile : SettingsFile)
            .new(path: target.path, agent: target.name, claim: record.claim(target.path), home: paths.home)
        end

        # @param target [Target]
        # @return [PluginSource]
        def plugin(target) = PluginSource.new(runtime: File.join(paths.hooks_source, "runtime.ts"), adapter: target.adapter)

        # @return [Array<Change>] what takes back the hooks of agents the configuration no longer lists
        def abandoned
          record.files.reject { |_, claim| configuration.known_agents.include?(claim.agent) }
                .map { |path, claim| Destination.for(path, claim, home: paths.home).plan(nil) }
        end
      end
    end
  end
end

# frozen_string_literal: true

module Dot
  module Agent
    class Hooks
      # One run of `dota hooks`: chooses the agents, works out every file
      # first, and only then writes, so a file that cannot be merged into
      # stops the run before any other is touched.
      class Installation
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
          remind_about_trust(changes)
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

          entries = [] if name == "grok" && through_claude?(chosen)
          kept, notes = target.dialect.translate(entries)
          notes.each { reporter.warn("#{name}: #{it}") }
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
        # in its own directory would say the same twice.
        #
        # @param chosen [Array<String>]
        # @return [Boolean]
        def through_claude?(chosen)
          return false unless chosen.include?("claude") || record.claim(targets["claude"].path)

          reporter.note("grok: it reads the hooks in Claude Code's settings.json by itself, so it needs none of its own")
          true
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

        # @param changes [Array<Change>]
        # @return [void]
        def remind_about_trust(changes)
          return unless changes.any? { it.path == targets["codex"].path && it.after }

          reporter.note("codex: it runs a new or changed hook only after you trust it; open /hooks in Codex")
        end
      end
    end
  end
end

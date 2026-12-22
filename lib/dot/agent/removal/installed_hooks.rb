# frozen_string_literal: true

module Dot
  module Agent
    class Removal
      # The hooks `dota hooks` put into the agents' own files. They go first:
      # they run scripts of the profile, which goes last.
      class InstalledHooks
        # @param paths [Paths]
        # @param reporter [Reporter]
        # @raise [ConfigError] when the record of the hooks, or a file they are in, cannot be read
        def initialize(paths:, reporter:)
          @hooks = Hooks.new(paths:, reporter:)
          @reporter = reporter
          @removable = hooks.installed
          @edited = hooks.edited
        end

        # @return [void]
        def show = removable.each { reporter.say("    #{it} (a hook)") }

        # @param scripts [String, nil] the profile's directory, when it will be gone
        # @return [void]
        def show_kept(scripts)
          edited.each do |hook|
            broken = "; it runs a script of the profile, which is removed, so change it or take it out" if scripts && hook.include?("#{scripts}/")
            reporter.warn("#{hook} kept: changed since dota added it#{broken}")
          end
        end

        # @return [void]
        # @raise [ConfigError] when they are not what the list showed; nothing has been removed then
        def unchanged!
          return if hooks.installed == removable

          raise ConfigError, "nothing was removed: the hooks changed since the list was shown; run it again"
        end

        # @return [void]
        # @raise [Error] at the first file that cannot be written
        def remove
          hooks.remove
        rescue SystemCallError => e
          raise Error, "could not take the hooks out: #{e.message}. The profile is still there; fix that and run it again"
        end

        private

        # @return [Hooks]
        attr_reader :hooks

        # @return [Reporter]
        attr_reader :reporter

        # @return [Array<String>] one line per hook or plugin that is still as dota added it
        attr_reader :removable

        # @return [Array<String>]
        attr_reader :edited
      end
    end
  end
end

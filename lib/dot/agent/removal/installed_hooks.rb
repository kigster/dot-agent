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

        # @param profile [String] what is deleted: the profile, or the link to it that hooks go through
        # @return [void]
        def show_kept(profile)
          broken = hooks.left_running(profile)
          broken.each do |hook|
            reporter.warn("#{hook} kept, but it runs something in the profile, which goes: delete this hook from that file, " \
                          "or the agent may refuse what it guards")
          end
          edited.reject { |hook| broken.any? { it.start_with?(hook) } }.each { reporter.warn("#{it} kept: changed since dota added it") }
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

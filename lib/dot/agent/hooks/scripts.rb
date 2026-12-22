# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    class Hooks
      # Replaces the `script:` of a handler with the absolute path of that
      # file in the profile, as one shell command with its arguments quoted,
      # the only form every agent reads. The file is looked at, never run.
      class Scripts
        # @param profile [String] the profile directory
        def initialize(profile)
          @profile = File.expand_path(profile)
        end

        # @param entries [Array<Entry>]
        # @return [Array<Entry>] the same, each `script` now a `command`
        # @raise [ConfigError] naming every script that is missing, a link, or not executable
        def resolve(entries)
          faults = entries.filter_map { it.handler["script"] }.uniq.filter_map { fault(it) }
          raise ConfigError, faults.join("\n") if faults.any?

          entries.map { it.handler.key?("script") ? it.with(handler: command(it.handler)) : it }
        end

        private

        # @return [String]
        attr_reader :profile

        # @param handler [Hash]
        # @return [Hash]
        def command(handler)
          words = [File.join(profile, handler["script"]), *handler["args"]]
          { "type" => "command", "command" => words.shelljoin }.merge(handler.except("type", "script", "args"))
        end

        # @param script [String] relative to the profile
        # @return [String, nil] what is wrong with it
        # @raise [ConfigError] when a link leads to it
        def fault(script)
          file = SafePath.child!(File.realpath(profile), script)
          return "hooks: there is no #{script} in the profile" unless File.file?(file)

          "hooks: #{script} is not executable; run chmod +x #{Shellwords.escape(File.join(profile, script))}" unless File.executable?(file)
        end
      end
    end
  end
end

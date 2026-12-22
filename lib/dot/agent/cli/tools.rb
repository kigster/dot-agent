# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    module CLI
      # The shared shape of `agents` and `executables`: report, install or
      # update the entries one block of the configuration lists. A subclass
      # names the block.
      class Tools < Command
        # The verbs a person types; `list` is the library's report, which
        # takes no verb.
        VERBS = %w[list install update].freeze

        argument :verb, desc: "list (the default) reports, install installs what is missing, update runs each update: line"
        argument :names, type: :array, desc: "Only these entries; every entry when none is named"

        option :reinstall, type: :boolean, default: false, desc: "With install: run the installer even for an entry already here"
        option :dry_run, type: :boolean, default: false, aliases: ["-n"], desc: "With install or update: say what would happen, change nothing"

        # @param verb [String, nil]
        # @param names [Array<String>, nil]
        # @param reinstall [Boolean]
        # @param dry_run [Boolean]
        # @return [void]
        # @raise [UsageError] for a verb outside {VERBS}, or a flag the verb does not take
        def call(verb: nil, names: [], reinstall: false, dry_run: false, profile: nil, **)
          paths = paths(profile:)
          verb ||= "list"
          unknown!(verb) unless VERBS.include?(verb)
          raise UsageError, "--reinstall goes with install, not #{verb}" if reinstall && verb != "install"
          raise UsageError, "list changes nothing, so it takes no --dry-run" if dry_run && verb == "list"

          Sources.new(paths:, reporter: verb == "list" ? report : reporter)
                 .tools(kind, verb == "list" ? nil : verb, Array(names), dry_run:, reinstall:)
        end

        private

        # @return [Reporter] the list is what was asked for, not progress, so it goes to STDOUT
        def report = Reporter.new(err: out)

        # @param verb [String] often an entry's name, typed without `install`
        # @return [void]
        # @raise [UsageError]
        def unknown!(verb)
          raise UsageError, "unknown verb #{verb.inspect}, expected #{VERBS.join(", ")}; " \
                            "if #{verb.inspect} is an entry, run `dota #{kind} install #{verb.shellescape}`"
        end

        # @return [String] "agents" or "executables", the configuration block
        def kind = raise(NotImplementedError, "#{self.class} must name its block")
      end
    end
  end
end

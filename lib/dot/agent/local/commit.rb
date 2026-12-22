# frozen_string_literal: true

module Dot
  module Agent
    module Local
      # `dota local commit`.
      class Commit < Operation
        # @param message [String]
        # @return [void]
        # @raise [UsageError, ConfigError]
        def call(message:)
          raise UsageError, "the commit message is empty" if message.strip.empty?

          ConfigurationCheck.call(paths:, reporter:)
          repository!
          changes = git.changes
          return reporter.note("nothing to commit; your profile has no changes") if changes.empty?

          git.committable!
          changes.each { reporter.say("    #{it}") }
          return reporter.note("dry run: would commit these as #{message.inspect}") if dry_run

          git.commit(message:)
          reporter.ok("committed your profile as #{message.inspect}")
          reporter.note("next: #{dota("local push")}")
        end
      end
    end
  end
end

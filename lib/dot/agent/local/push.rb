# frozen_string_literal: true

module Dot
  module Agent
    module Local
      # `dota local push`.
      class Push < Operation
        # Pushes even when nothing seems new, since only `origin` knows.
        #
        # @return [void]
        # @raise [ConfigError]
        def call
          repository!
          origin!
          raise ConfigError, "your profile has no commit to push; run #{dota("local commit")} first" unless git.head

          reporter.warn("changes that are not committed stay here; commit them with #{dota("local commit")}") if git.changed?
          Suspects.new(paths:, reporter:).in_unpushed?(git)
          return reporter.note("dry run: would run `#{git.command(:push)}`, to #{git.destination}") if dry_run

          git.push
          reporter.ok("pushed your profile to origin (#{git.destination})")
        end
      end
    end
  end
end

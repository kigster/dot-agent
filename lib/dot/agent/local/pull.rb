# frozen_string_literal: true

module Dot
  module Agent
    module Local
      # `dota local pull`.
      class Pull < Operation
        # @return [void]
        # @raise [ConfigError]
        def call
          repository!
          origin!
          raise ConfigError, "your profile has changes that are not committed; run #{dota("local commit")} first" if git.changed?

          git.pullable!
          return reporter.note("dry run: would run `#{git.command(:pull)}`") if dry_run

          before = git.head
          git.pull
          return reporter.ok("your profile is up to date with origin") if git.head == before

          reporter.ok("updated your profile from origin")
          reporter.note("next: #{dota("install")}")
        end
      end
    end
  end
end

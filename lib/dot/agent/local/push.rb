# frozen_string_literal: true

module Dot
  module Agent
    module Local
      # `dota local push`.
      class Push < Operation
        # Pushes even when nothing seems new, since only `origin` knows, and
        # never what origin dropped. A dry run judges that from what git saw of
        # origin last, since it reaches no network.
        #
        # @return [void]
        # @raise [ProfileGit::Dropped] when origin dropped commits the profile still has
        # @raise [ConfigError]
        def call
          repository!
          origin!
          raise ConfigError, "your profile has no commit to push; run #{dota("local commit")} first" unless git.head

          reporter.warn("changes that are not committed stay here; commit them with #{dota("local commit")}") if git.changed?
          Suspects.new(paths:, reporter:).in_unpushed?(git)
          if dry_run
            git.refuse_republishing!(git.tracked, lead: "nothing was pushed")
            return reporter.note("dry run: would run `#{git.command(:push)}`, to #{git.destination}")
          end

          git.push
          reporter.ok("pushed your profile to origin (#{git.destination})")
        end
      end
    end
  end
end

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
          git.pullable!
          files = uncommitted
          return preview(files) if dry_run

          reunion.sweep
          before = git.head
          target = target(git.fetch_branch, files)
          return reporter.ok("your profile is up to date with origin") if target.commit == before || git.ancestor?(target.commit, before)

          both = reunion.move(target.commit, files, retry_with: files.empty? && target.merged.empty? ? git.command(:pull) : plain("local pull"))
          report(target.merged, both)
        end

        private

        # @return [Reunion]
        def reunion = @reunion ||= Reunion.new(git:, profile: paths.profile)

        # @return [Array<String>] the files of dota's with changes that are not committed
        # @raise [ConfigError] when there are other changes, or a merge is not finished
        def uncommitted
          files = reunion.uncommitted
          git.settled!("then run: #{plain("local pull")}") if files.any?
          files
        rescue Foreign => e
          raise ConfigError, "your profile has changes that are not committed: #{e.message}; run #{dota("local commit")} first"
        end

        # @param theirs [String]
        # @param files [Array<String>] with changes that are not committed
        # @return [Reunion::Target]
        # @raise [ConfigError] when both sides have commits, and those here are not dota's alone
        def target(theirs, files)
          reunion.target(theirs)
        rescue Foreign => e
          raise ConfigError, "your profile and origin both have new commits, and yours change #{e.message}. To put yours on top of origin's, " \
                             "run#{" #{dota("local commit")} first, then" if files.any?}: #{git.reconcile}"
        end

        # @param merged [Array<String>]
        # @param both [Array<String>]
        # @return [void]
        def report(merged, both)
          reporter.ok("updated your profile from origin")
          reporter.note("merged your commits with origin's: yours changed only #{merged.join(", ")}, which dota writes") if merged.any?
          both.each { reporter.note("#{it} changed here and at origin: kept what both added") }
          reporter.note("next: #{dota("install")}#{", and #{dota("local push")} to share the merge" if merged.any?}")
        end

        # @param files [Array<String>]
        # @return [void]
        def preview(files)
          reporter.note("dry run: would run `#{git.command(:pull)}`")
          reporter.note("dry run: would keep the rows of both sides in #{files.join(", ")}") if files.any?
          return unless git.unpushed? && git.upstream

          base = git.merge_base("HEAD", git.upstream)
          reporter.note("dry run: would merge your commits with origin's when both have new ones") if reunion.committed(base)
        rescue Foreign => e
          reporter.note("dry run: would stop if origin has new commits too, since yours change #{e.message}")
        end

        # @param words [String]
        # @return [String] as {#dota}, without backticks
        def plain(words) = dota(words).delete("`")
      end
    end
  end
end

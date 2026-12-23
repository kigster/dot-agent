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

          SharedFiles.sweep(paths.profile)
          before = git.head
          theirs = git.fetch_branch
          target = target(theirs, files)
          # Up to date, or a merge the next push would share: neither may keep what origin dropped.
          git.refuse_republishing!(theirs)
          return reporter.ok("your profile is up to date with origin") if target.commit == before || git.ancestor?(target.commit, before)

          both = reunion.move(target.commit, files, retry_with: files.empty? && target.merged.empty? ? git.command(:pull) : plain("local pull"))
          report(target.merged, both)
        end

        private

        # @return [Reunion]
        def reunion = @reunion ||= Reunion.new(git:, profile: paths.profile)

        # Conflicts come first: no other advice works before they are resolved.
        #
        # @return [Array<String>] the files of dota's with changes that are not committed
        # @raise [ConfigError] when there are other changes, git's index holds lines that are nowhere else, or a merge is not finished
        def uncommitted
          git.refuse_conflicts!
          files = reunion.uncommitted
          git.settled!("then run: #{plain("local pull")}") if files.any?
          files
        rescue Foreign => e
          raise ConfigError, "your profile has changes that are not committed: #{e.message}; run #{dota("local commit")} first"
        rescue Staged => e
          raise ConfigError, "#{e.message} #{e.files.one? ? "is" : "are"} staged with changes that are in neither the file nor your last commit, " \
                             "which a pull would drop. Commit what is staged with `#{git.command(:commit_staged)}`, or unstage with " \
                             "`#{git.command(:unstage, only: e.files)}`, then run: #{plain("local pull")}"
        end

        # @param theirs [String]
        # @param files [Array<String>] with changes that are not committed
        # @return [Reunion::Target]
        # @raise [ConfigError] when both sides have commits, and those here are not dota's alone
        def target(theirs, files)
          reunion.target(theirs)
        rescue Foreign => e
          raise ConfigError, "#{explain(theirs, e.message)}, run#{" #{dota("local commit")} first, then" if files.any?}: #{git.reconcile(theirs)}"
        end

        # @param theirs [String]
        # @param changed [String] the files
        # @return [String] what is in the way, and what the command after it is for
        def explain(theirs, changed)
          return "your profile and origin both have new commits, and yours change #{changed}. To put yours on top of origin's" unless git.dropped_by(theirs)

          "origin's history was rewritten, and your profile still has commits that are gone there. Yours change #{changed}. " \
            "To leave out what is gone, and keep what was only here"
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

        # Says what a pull would do, from what git saw of origin last.
        #
        # @param files [Array<String>]
        # @return [void]
        def preview(files)
          reporter.note("dry run: would run `#{git.command(:pull)}`")
          reporter.note("dry run: would keep the rows of both sides in #{files.join(", ")}") if files.any?
          git.refuse_republishing!(git.tracked)
          return unless git.unpushed? && git.upstream

          reporter.note("dry run: would merge your commits with origin's when both have new ones") if reunion.committed(git.upstream)
        rescue ProfileGit::Dropped => e
          reporter.note("dry run: would stop: #{e.message}")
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

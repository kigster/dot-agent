# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    module Local
      # Brings the profile to the commit `origin` has, past changes to the
      # {SharedFiles} that are here only.
      #
      # When both sides have commits, the merge is made beside the working
      # tree: its commit is complete before the profile changes, and moving to
      # it is a fast-forward, like any other pull. Nothing is rewritten and no
      # commit is dropped.
      #
      # Changes that are not committed go first into the file as it will be,
      # with the rows of both sides. Then git is told that it has origin's
      # version, since a fast-forward leaves such a file alone, and the branch
      # moves. A run killed on the way leaves the old commit and a file that
      # lacks nothing, so the next pull finishes.
      class Reunion
        # @return [String] the message of a merge
        MESSAGE = "Merge the profile from origin"

        # What there is to do.
        #
        # @!attribute [r] commit
        #   @return [String] where the branch goes
        # @!attribute [r] merged
        #   @return [Array<String>] the files whose commits here were merged with origin's
        Target = Data.define(:commit, :merged)

        # @param git [ProfileGit]
        # @param profile [String] the profile directory
        def initialize(git:, profile:)
          @git = git
          @profile = File.realpath(profile)
          @versions = Versions.new(git)
        end

        # @return [Array<String>] the files with changes that are not committed
        # @raise [Foreign] when one is not dota's alone
        def uncommitted
          files = git.changes.map { it[3..] }.reject { SharedFiles.leftover?(it) }
          refuse_foreign!(files) { SharedFiles.ours?(it, versions.text("HEAD", it), here(it)) }
        end

        # Deletes what a killed `install` left beside the files, which git
        # would take for new ones.
        #
        # @return [void]
        def sweep
          SharedFiles::KINDS.keys.map { File.dirname(it) }.uniq.each do |folder|
            SafePath.sweep(File.join(profile, folder)) { SharedFiles.leftover?(File.join(folder, it)) }
          end
        end

        # Judges each commit, not only what they come to: a merge keeps them
        # all, and the next push publishes them. What one added and a later one
        # took out, a secret perhaps, would be at origin for good.
        #
        # @param theirs [String] a commit
        # @return [Array<String>] the files that differ from the last commit both sides have
        # @raise [Foreign] when a commit here changed a file that is not dota's alone
        def committed(theirs)
          commits = versions.commits_beyond(theirs)
          refuse_foreign!(versions.touched_by(*commits.map(&:first))) { true }
          commits.each { |commit, *parents| refuse_foreign!(versions.touched_by(commit)) { ours_in?(it, commit, parents) } }
          refuse_foreign!(versions.changed_since(git.merge_base("HEAD", theirs))) { true }
        end

        # @param theirs [String] the commit `origin` has
        # @return [Target]
        # @raise [Foreign] when both sides have commits, and those here change a file that is not dota's alone
        def target(theirs)
          base = git.merge_base("HEAD", theirs)
          return Target.new(commit: theirs, merged: []) if [theirs, git.head].include?(base)

          files = committed(theirs)
          texts = files.to_h { [it, SharedFiles.merge(it, base: versions.text(base, it), here: versions.text("HEAD", it), there: versions.text(theirs, it))] }
          Target.new(commit: versions.merge_beside(theirs, texts.compact, message: MESSAGE), merged: files)
        end

        # Moves the branch, or leaves everything as it was. Signals wait: this
        # needs no network and takes a moment.
        #
        # @param commit [String]
        # @param files [Array<String>] those of {#uncommitted}
        # @param retry_with [String] the command to run when git refuses
        # @return [Array<String>] the files that hold what both sides added
        # @raise [ConfigError] when git cannot fast-forward
        def move(commit, files, retry_with:)
          both = files.reject { versions.entry("HEAD", it) == versions.entry(commit, it) }
          Checkout.shield do
            before = both.to_h { [it, [here(it), versions.staged(it)]] }
            moved = false
            both.each { prepare(it, commit) }
            git.fast_forward(commit, retry_with:)
            moved = true
            before.each { |file, (text, _)| write(file, text) if text && !versions.entry(commit, file) }
          ensure
            before.each { |file, (text, entry)| write(file, text) && versions.stage(file, entry) } unless moved
          end
          both
        end

        private

        # @return [ProfileGit]
        attr_reader :git

        # @return [String]
        attr_reader :profile

        # @return [Versions]
        attr_reader :versions

        # @param file [String] one of dota's
        # @param commit [String]
        # @param parents [Array<String>] none for the first commit
        # @return [Boolean] whether only dota changed it there, seen from one of the parents
        def ours_in?(file, commit, parents)
          after = versions.text(commit, file)
          (parents.empty? ? [nil] : parents.map { versions.text(it, file) }).any? { SharedFiles.ours?(file, it, after) }
        end

        # @param files [Array<String>]
        # @yieldparam file [String] one of dota's
        # @yieldreturn [Boolean] whether only dota changed it
        # @return [Array<String>] files
        # @raise [Foreign] naming the others
        def refuse_foreign!(files)
          foreign = files.reject { SharedFiles.include?(it) && yield(it) }
          foreign.empty? ? files : raise(Foreign, foreign)
        end

        # @param file [String]
        # @return [String, nil] what it holds now
        # @raise [ConfigError] when it is a link
        def here(file)
          path = SafePath.child!(profile, file)
          File.read(path, encoding: Encoding::UTF_8) if File.file?(path)
        end

        # A file that origin deleted has to be out of git's way, and is put
        # back once the branch moved. It only lists what the next install
        # would list again.
        #
        # @param file [String]
        # @param commit [String]
        # @return [void]
        def prepare(file, commit)
          entry = versions.entry(commit, file)
          return write(file, nil) unless entry

          write(file, SharedFiles.merge(file, base: versions.text("HEAD", file), here: here(file), there: versions.text(commit, file)))
          versions.stage(file, entry)
        end

        # In git's own folder, so that no commit can take what a killed run left.
        #
        # @return [String]
        def scratch = @scratch ||= File.join(git.read("rev-parse", "--absolute-git-dir").chomp, "dota-pull.tmp")

        # @param file [String]
        # @param text [String, nil] nil deletes it
        # @return [true]
        def write(file, text)
          path = SafePath.child!(profile, file)
          return FileUtils.rm_f(path) && true unless text

          FileUtils.mkdir_p(File.dirname(path))
          File.write(scratch, text)
          File.rename(scratch, path)
          true
        end
      end
    end
  end
end

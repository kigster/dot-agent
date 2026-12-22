# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    class Removal
      # What to tell a person about the files a new clone would not give back:
      # why each is one, and what saves it. A file the profile tracks is never
      # to be moved out, since the next commit would delete it at origin too.
      class Losses
        # @return [Integer] how many paths are named
        SHOWN = 10

        # @param paths [Array<String>]
        # @return [String] the first of them, and the number of the rest
        def self.list(paths) = paths.first(SHOWN).join(", ") + (paths.size > SHOWN ? " and #{paths.size - SHOWN} more" : "")

        # @param git [ProfileGit]
        # @param directory [String] the profile
        # @param strays [Array<String>] as {Strays#call}
        def initialize(git:, directory:, strays:)
          @git = git
          @directory = directory
          @repositories, files = strays.partition { it.end_with?("/") }
          @tracked, @untracked = files.partition { committed.include?(it.downcase) }
        end

        # @return [String]
        def to_s
          large, changed = tracked.partition { filters[it] == "lfs" }
          ["holds what a new clone from origin would not have.", *(lfs(large) if large.any?), *(hidden(changed) if changed.any?),
           *(nested if repositories.any?), *(ignored if untracked.any?)].join(" ")
        end

        private

        # @return [ProfileGit]
        attr_reader :git

        # @return [String]
        attr_reader :directory

        # @return [Array<String>] folders with a `.git` of their own
        attr_reader :repositories

        # @return [Array<String>]
        attr_reader :tracked

        # @return [Array<String>]
        attr_reader :untracked

        # @return [Array<String>] the paths in the index, in lower case: macOS takes `About.md` for `about.md`
        def committed = @committed ||= git.read("ls-files", "-z").split("\0").map(&:downcase)

        # @return [Hash{String => String}] the `filter` attribute of each tracked file
        def filters
          @filters ||= git.read("check-attr", "-z", "filter", "--", *tracked).split("\0").each_slice(3).to_h { |path, _, value| [path, value] }
        end

        # @param files [Array<String>]
        # @return [String]
        def lfs(files)
          "git-lfs keeps the content of #{list(files)}, and dota cannot tell whether origin has it: run " \
            "`git -C #{directory.shellescape} lfs push --all origin`, then delete the profile by hand."
        end

        # @param files [Array<String>]
        # @return [String]
        def hidden(files)
          "The text on disk of #{list(files)} is not the text that is committed, and git does not say so, because of a filter or " \
            "attribute, or a flag in its index: leave the file where it is, save a copy of it outside the profile, then delete the profile by hand."
        end

        # @return [String]
        def nested
          "#{list(repositories)} is a git repository of its own: push it to a remote of its own, then move its .git out of the profile."
        end

        # @return [String]
        def ignored = "git ignores #{list(untracked)}: move it out of the profile, or delete it."

        # @param paths [Array<String>]
        # @return [String]
        def list(paths) = self.class.list(paths)
      end
    end
  end
end

# frozen_string_literal: true

module Dot
  module Agent
    class Gather
      # What to know before gathered files are committed: which look like they
      # hold a secret, and which git will leave out.
      class Warnings
        # @return [Integer] how many lines a list has; the rest are counted
        SHOWN = 20

        # @param paths [Paths]
        # @param reporter [Reporter]
        # @param git [ProfileGit]
        def initialize(paths:, reporter:, git:)
          @reporter = reporter
          @git = git
          @suspects = Suspects.new(paths:, reporter:)
        end

        # Names each suspicious file and line, never what is on it.
        #
        # @param files [Array<String>] absolute
        # @return [Boolean] whether there is any
        def secrets?(files) = suspects.in_files?(files)

        # What the profile's .gitignore keeps out never reaches another machine.
        # A folder that is ignored as a whole is one line.
        #
        # @return [void]
        def ignored
          return unless git.repository?

          out = git.read("--no-optional-locks", "ls-files", "-z", "--others", "--ignored", "--exclude-standard", "--directory", "--", Vault::FOLDER)
          list(out.split("\0").sort_by { it.end_with?("/") ? 0 : 1 }) { "git ignores #{Sources::Labels.printable(it)}, so other machines will not get it" }
        rescue ConfigError
          nil # the offer to commit says what is wrong with the repository
        end

        # @param paths [Array<String>] files and folders, absolute
        # @return [Array<String>] every file in them, links followed as the copy follows them
        def files(paths)
          paths.flat_map do |path|
            File.directory?(path) ? files((Dir.children(path) - [".git"]).sort.map { File.join(path, it) }) : [path]
          end
        end

        private

        # @return [Reporter]
        attr_reader :reporter

        # @return [ProfileGit]
        attr_reader :git

        # @return [Suspects]
        attr_reader :suspects

        # @param things [Array]
        # @yield each of the first {SHOWN}
        # @yieldreturn [String] its line
        # @return [void]
        def list(things)
          things.first(SHOWN).each { reporter.warn(yield(*it)) }
          reporter.warn("... and #{things.size - SHOWN} more") if things.size > SHOWN
        end
      end
    end
  end
end

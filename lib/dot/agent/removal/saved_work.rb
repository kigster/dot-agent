# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    class Removal
      # Whether everything in the profile's repository is also at `origin`, so
      # that deleting it loses nothing. Anything git cannot answer counts as no.
      # It asks what git knows here and does not contact the remote.
      class SavedWork
        # git's own variables would send every question to another repository.
        #
        # @return [Hash{String => nil}] unset for each call
        ENVIRONMENT = %w[GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_NAMESPACE].to_h { [it, nil] }.freeze

        # @return [Regexp] ignored files nobody would miss: the gem's schema, which every install rewrites, and Finder's
        DISPOSABLE = %r{\A(config/configuration\.schema\.json|(.*/)?\.DS_Store)\z}

        # @return [String] the way out of a repository inside the profile
        NESTED = "Move them out of the profile, or delete their .git, then commit and push their files"

        # @return [String] the way out of a file git does not look at
        HIDDEN = "Run `git update-index --no-skip-worktree` and `--no-assume-unchanged` on them, then look at `git status`"

        # @return [Integer] how many paths a refusal names
        SHOWN = 10

        # @param directory [String] the profile
        # @param runner [Sources::Runner]
        def initialize(directory:, runner:)
          @directory = directory
          @runner = runner
        end

        # @return [void]
        # @raise [ConfigError] naming what would be lost, and the command that saves it
        def check!
          repository!
          vouched!
          committed!
          pushed!
        end

        private

        # @return [String]
        attr_reader :directory

        # @return [Sources::Runner]
        attr_reader :runner

        # git looks for a repository in every folder above too, and would
        # answer for a home directory kept in git.
        #
        # @return [void]
        def repository!
          top = git("rev-parse", "--show-toplevel")&.chomp
          return if top && File.exist?(top) && File.realpath(top) == File.realpath(directory)

          refuse("is not a git repository, so nothing else holds a copy of it")
        end

        # What git would call clean and origin does not have: of a repository
        # inside the profile git keeps only a commit's name, and it does not
        # look at a file marked skip-worktree or assume-unchanged.
        #
        # @return [void]
        def vouched!
          staged = entries("ls-files", "--stage", "-z")
          tagged = entries("ls-files", "-v", "-z")
          refuse("could not be checked for changes") unless staged && tagged

          nested = (staged.grep(/\A160000 /).map { it.split("\t", 2).last } + repositories).uniq.sort
          refuse("holds other git repositories, and origin has none of their work: #{list(nested)}. #{NESTED}") if nested.any?

          hidden = tagged.grep(/\A[Sa-z] /).map { it[2..] }
          refuse("has files git was told not to look at: #{list(hidden)}. #{HIDDEN}") if hidden.any?
        end

        # @return [Array<String>] every folder in the profile with a `.git` of its own, added or not
        def repositories
          Dir.glob("**/.git", File::FNM_DOTMATCH, base: directory).map { File.dirname(it) } - ["."]
        end

        # @return [void]
        def committed!
          listed = entries("--no-optional-locks", "status", "--porcelain", "-z", "--no-renames", "--untracked-files=all",
                           "--ignored=matching", "--ignore-submodules=none")
          refuse("could not be checked for changes") unless listed

          ignored, changed = listed.partition { it.start_with?("!! ") }.map { |lines| lines.map { it[3..] } }
          refuse("has changes that are not committed: #{list(changed)}. Run `dota local commit`, then `dota local push`") if changed.any?

          precious = ignored.grep_v(DISPOSABLE)
          refuse("holds files git ignores, which are saved nowhere: #{list(precious)}. Move or delete them") if precious.any?
        end

        # @return [void]
        def pushed!
          refuse("has no origin, so nothing else holds a copy of it. Add one, then run `dota local push`") unless git("remote", "get-url", "origin")
          refuse("has commits that are not pushed. Run `dota local push`") unless pushed?("HEAD")
          return if pushed?("--all")

          refuse("has another branch, a tag or a stash that is not pushed. " \
                 "`git -C #{directory.shellescape} log --all --not --remotes=origin` shows it")
        end

        # @param revision [String]
        # @return [Boolean] whether origin had every commit it reaches when git last talked to it
        def pushed?(revision) = git("rev-list", "--count", revision, "--not", "--remotes=origin")&.strip == "0"

        # @param paths [Array<String>]
        # @return [String]
        def list(paths) = paths.first(SHOWN).join(", ") + (paths.size > SHOWN ? " and #{paths.size - SHOWN} more" : "")

        # @overload entries(*arguments)
        #   @param arguments [Array<String>] a command that ends each entry with a NUL
        # @return [Array<String>, nil] nil when git failed
        def entries(*) = git(*)&.split("\0")

        # @overload git(*arguments)
        #   @param arguments [Array<String>]
        # @return [String, nil] what git printed; nil when it failed or is not there
        def git(*)
          out, _err, status = runner.capture(ENVIRONMENT, "git", "-C", directory, *)
          out if status.success?
        rescue SystemCallError
          nil
        end

        # @param reason [String]
        # @return [void]
        # @raise [ConfigError]
        def refuse(reason) = raise(ConfigError, "nothing was removed: the profile #{directory} #{reason}")
      end
    end
  end
end

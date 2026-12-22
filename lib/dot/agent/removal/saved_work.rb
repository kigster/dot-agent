# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    class Removal
      # Whether everything in the profile's repository is also at `origin`, so
      # that deleting it loses nothing. Anything git cannot answer counts as no.
      # It asks what git knows here and does not contact the remote.
      #
      # It asks more than {ProfileGit#changed?} and {ProfileGit#unpushed?}: a
      # commit may leave things behind that a deletion must not.
      class SavedWork
        # @return [Regexp] ignored files nobody would miss: the gem's schema, which every install rewrites, and Finder's
        DISPOSABLE = %r{\A(config/configuration\.schema\.json|(.*/)?\.DS_Store)\z}

        # @return [Regexp] what `dota configure` moved aside, which the profile's .gitignore keeps out of git. A
        #   person who ran it twice has some, so they do not stop a removal; the list shows them instead
        BACKUP = %r{\Aconfig/[^/]+\.backup\.on\.\d{4}-\d\d-\d\d(-\d+)?\z}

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
          @git = ProfileGit.new(directory:, runner:)
        end

        # @return [Array<String>] the configurations moved aside, relative to the profile: the one thing
        #   here that nothing else holds
        # @raise [ConfigError] naming what would be lost, and the command that saves it
        def check!
          vouched!
          backups = committed!
          pushed!
          backups
        rescue ConfigError => e
          raise ConfigError, "nothing was removed: #{e.message}"
        end

        private

        # @return [String]
        attr_reader :directory

        # @return [ProfileGit]
        attr_reader :git

        # What git would call clean and origin does not have: of a repository
        # inside the profile git keeps only a commit's name, and it does not
        # look at a file marked skip-worktree or assume-unchanged.
        #
        # @return [void]
        def vouched!
          links = entries("ls-files", "--stage", "-z").select { it.start_with?(ProfileGit::GITLINK) }
          nested = (links.map { it.split("\t", 2).last } + repositories).uniq.sort
          refuse("holds other git repositories, and origin has none of their work: #{list(nested)}. #{NESTED}") if nested.any?

          hidden = entries("ls-files", "-v", "-z").grep(/\A[Sa-z] /).map { it[2..] }
          refuse("has files git was told not to look at: #{list(hidden)}. #{HIDDEN}") if hidden.any?
        end

        # @return [Array<String>] every folder in the profile with a `.git` of its own, added or not
        def repositories
          Dir.glob("**/.git", File::FNM_DOTMATCH, base: directory).map { File.dirname(it) } - ["."]
        end

        # @return [Array<String>] the ignored files that are only {BACKUP}s
        def committed!
          listed = entries("--no-optional-locks", "status", "--porcelain", "-z", "--no-renames", "--untracked-files=all",
                           "--ignored=matching", "--ignore-submodules=none")
          ignored, changed = listed.partition { it.start_with?("!! ") }.map { |lines| lines.map { it[3..] } }
          refuse("has changes that are not committed: #{list(changed)}. Run `dota local commit`, then `dota local push`") if changed.any?

          backups, precious = ignored.grep_v(DISPOSABLE).partition { it.match?(BACKUP) }
          refuse("holds files git ignores, which are saved nowhere: #{list(precious)}. Move or delete them") if precious.any?

          backups
        end

        # @return [void]
        def pushed!
          refuse("has no origin, so nothing else holds a copy of it. Add one, then run `dota local push`") unless git.origin?
          refuse("has commits that are not pushed. Run `dota local push`") unless pushed?("HEAD")
          return if pushed?("--all")

          refuse("has another branch, a tag or a stash that is not pushed. " \
                 "`git -C #{directory.shellescape} log --all --not --remotes=origin` shows it")
        end

        # @param revision [String]
        # @return [Boolean] whether origin had every commit it reaches when git last talked to it
        def pushed?(revision) = git.read("rev-list", "--count", revision, "--not", "--remotes=origin").strip == "0"

        # @param paths [Array<String>]
        # @return [String]
        def list(paths) = paths.first(SHOWN).join(", ") + (paths.size > SHOWN ? " and #{paths.size - SHOWN} more" : "")

        # @overload entries(*arguments)
        #   @param arguments [Array<String>] a command that ends each entry with a NUL
        # @return [Array<String>]
        def entries(*) = git.read(*).split("\0")

        # @param reason [String]
        # @return [void]
        # @raise [ConfigError]
        def refuse(reason) = raise(ConfigError, "the profile #{directory} #{reason}")
      end
    end
  end
end

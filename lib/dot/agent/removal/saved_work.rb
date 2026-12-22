# frozen_string_literal: true

require "shellwords"
require "tmpdir"

module Dot
  module Agent
    class Removal
      # Whether `origin` can give back everything in the profile, so that
      # deleting it loses nothing. Anything git cannot answer counts as no.
      #
      # It asks origin which commits it has, then checks out HEAD in a scratch
      # directory and compares every file with it ({Strays}). `git status`
      # alone will not do: git calls a file clean when a filter, an ignore rule
      # or a flag in its index hides what is in it.
      class SavedWork
        # @return [Regexp] files nobody would miss: the gem's schema, which every install rewrites, and Finder's
        DISPOSABLE = %r{\A(config/configuration\.schema\.json|(.*/)?\.DS_Store)\z}

        # @return [Regexp] the configurations `dota configure` moved aside, which the profile's .gitignore keeps out
        #   of git. A person who ran it twice has some, so they do not stop a removal; the list shows them instead
        BACKUP = %r{\Aconfig/configuration\.yml\.backup\.on\.\d{4}-\d\d-\d\d(-\d+)?\z}

        # @return [Hash{String => String}] what git keeps in `.git` for work that is not in a commit of the
        #   profile's own => the way out
        INSIDE = {
          "modules" => "keeps submodule repositories in .git/modules, and their commits may be nowhere else. Push them, then delete that folder",
          "worktrees" => "has other worktrees, which stop working without it. `git worktree list` names them; " \
                         "run `git worktree remove` on each, or `git worktree prune` when they are gone"
        }.freeze

        # @return [Integer] how many paths a refusal names
        SHOWN = 10

        # @param directory [String] the profile
        # @param runner [Sources::Runner]
        def initialize(directory:, runner:)
          @directory = directory
          @git = ProfileGit.new(directory:, runner:)
        end

        # @param offline [Boolean] trust what git last saw at origin, instead of asking it
        # @return [Array<String>] the configurations moved aside, relative to the profile: the one thing
        #   here that nothing else holds
        # @raise [ConfigError] naming what would be lost, and what to do about it
        def check!(offline: false)
          committed!
          alone!
          elsewhere!
          git.fetch unless offline
          pushed!
          given_back!
        rescue ConfigError => e
          raise ConfigError, "nothing was removed: #{e.message}"
        end

        private

        # @return [String]
        attr_reader :directory

        # @return [ProfileGit]
        attr_reader :git

        # @return [void]
        def committed!
          changes = git.changes.map { it[3..] }
          refuse("has changes that are not committed: #{list(changes)}. Run `dota local commit`, then `dota local push`") if changes.any?
        end

        # @return [void]
        def alone!
          INSIDE.each { |folder, reason| refuse(reason) if Dir.glob("*", base: File.join(directory, ".git", folder)).any? }
        end

        # @return [void]
        def elsewhere!
          refuse("has no origin, so nothing else holds a copy of it. Add one, then run `dota local push`") unless git.origin?

          address = git.read("remote", "get-url", "origin").chomp.delete_prefix("file://")
          place = address.start_with?("/") ? address : File.join(directory, address)
          return unless File.exist?(place) && "#{File.realpath(place)}/".start_with?("#{File.realpath(directory)}/")

          refuse("has an origin that is inside it, and would go with it. Push it somewhere else")
        end

        # @return [void]
        def pushed!
          refuse("has commits that origin does not. Run `dota local push`") unless pushed?("HEAD")
          return if pushed?("--all")

          refuse("has another branch, a tag or a stash that origin does not. " \
                 "`git -C #{directory.shellescape} log --all --not --remotes=origin` shows it")
        end

        # @param revision [String]
        # @return [Boolean] whether origin has every commit it reaches
        def pushed?(revision) = git.read("rev-list", "--count", revision, "--not", "--remotes=origin").strip == "0"

        # @return [Array<String>] the files that are only {BACKUP}s
        def given_back!
          strays = Dir.mktmpdir("dot-agent-") do |scratch|
            git.check_out(git.head, into: scratch)
            Strays.new(directory:, checkout: scratch).call
          end
          backups, precious = strays.grep_v(DISPOSABLE).partition { it.match?(BACKUP) }
          return backups if precious.empty?

          refuse("holds what a new clone from origin would not have, though git may call it clean: #{list(precious)}. " \
                 "Each is ignored, filtered, hidden from git, or a repository of its own; move it out of the profile")
        end

        # @param paths [Array<String>]
        # @return [String]
        def list(paths) = paths.first(SHOWN).join(", ") + (paths.size > SHOWN ? " and #{paths.size - SHOWN} more" : "")

        # @param reason [String]
        # @return [void]
        # @raise [ConfigError]
        def refuse(reason) = raise(ConfigError, "the profile #{directory} #{reason}")
      end
    end
  end
end

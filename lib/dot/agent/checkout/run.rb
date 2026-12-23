# frozen_string_literal: true

require "fileutils"
require "shellwords"

module Dot
  module Agent
    module Checkout
      # One checkout: check the destination, clone into a private scratch
      # directory beside it, verify the clone is a profile, rename it into
      # place, and say what to do next. Whatever does not end in the rename is
      # undone: the scratch directory is removed, and so are the parent
      # directories this run created, if they are still empty.
      class Run
        # @param repository [Repository]
        # @param paths [Paths] `profile` is the destination
        # @param reporter [Reporter]
        # @param git [#clone]
        # @param configured [Boolean] whether the profile must have a configuration
        # @param branch [String, nil] the branch to check out; nil for the repository's default
        def initialize(repository:, paths:, reporter:, git:, configured: true, branch: nil)
          @repository = repository
          @paths = paths
          @reporter = reporter
          @git = git
          @configured = configured
          @branch = branch
          @parents = Parents.new(File.dirname(paths.profile))
        end

        # @param dry_run [Boolean] stop after checking the destination
        # @return [void]
        # @raise [ConfigError, Interrupted]
        def call(dry_run: false)
          Destination.new(path: target).free!
          return preview if dry_run

          place
          announce
        end

        private

        # @return [Repository]
        attr_reader :repository

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [#clone]
        attr_reader :git

        # @return [Boolean]
        attr_reader :configured

        # @return [String, nil]
        attr_reader :branch

        # @return [Parents]
        attr_reader :parents

        # @return [String] the profile directory
        def target = paths.profile

        # @return [void]
        def preview
          reporter.note("Would clone #{repository.display} into #{target}")
          reporter.note("Dry run: nothing cloned, nothing written")
        end

        # Clones into a scratch directory, proves the clone is a profile, and
        # renames it into place. A signal that reaches dota becomes
        # {Interrupted}; whichever way it ends, an unplaced clone is removed.
        #
        # @return [void]
        # @raise [ConfigError, Interrupted]
        def place
          placed = false
          parents.create
          scratch = make_scratch
          git.clone(repository, into: scratch, **{ branch: }.compact)
          ProfileCheck.new(paths: paths.with(profile: scratch)).verify!(repository, configured:)
          move_into_place(scratch)
          placed = true
        rescue SignalException
          raise Interrupted, "interrupted; nothing was written to #{target}"
        ensure
          discard(scratch) unless placed
        end

        # The scratch is private from its first byte: git clones into an
        # empty directory it did not create, and the mode stays as made here.
        #
        # @return [String] a new empty directory beside the target
        # @raise [ConfigError]
        def make_scratch
          scratch = SafePath.scratch_beside(target)
          Dir.mkdir(scratch, 0o700)
          scratch
        rescue SystemCallError => e
          raise ConfigError, "cannot create a scratch directory beside #{target}: #{e.message}"
        end

        # @param scratch [String]
        # @return [void]
        # @raise [ConfigError]
        def move_into_place(scratch)
          File.rename(scratch, target)
        rescue Errno::ENOTEMPTY, Errno::ENOTDIR, Errno::EEXIST
          raise ConfigError, "something appeared at #{target} while cloning; clone leaves it alone and removes the clone"
        rescue SystemCallError => e
          raise ConfigError, "cannot move the clone into #{target}: #{e.message}"
        end

        # @param scratch [String, nil]
        # @return [void]
        def discard(scratch)
          Shield.hold do
            FileUtils.rm_rf(scratch) if scratch
            parents.remove
          end
        end

        # @return [void]
        def announce
          reporter.ok("Cloned #{repository.display} into #{target}")
          reporter.note("Next: #{steps.join(", then ")}")
        end

        # @return [Array<String>] the commands that follow a clone
        def steps
          flag = paths.default_profile? ? "" : " --profile #{Shellwords.escape(target)}"
          return ["`dota configure#{flag}`"] unless File.exist?(paths.config_file)

          ["dota config validate#{flag}", "dota install --dry-run#{flag}", "dota install#{flag}"].map { "`#{it}`" }
        end
      end
    end
  end
end

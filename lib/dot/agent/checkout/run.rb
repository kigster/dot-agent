# frozen_string_literal: true

require "fileutils"
require "shellwords"

module Dot
  module Agent
    module Checkout
      # One checkout: check the destination, clone into a scratch directory
      # beside it, verify the clone is a profile, rename it into place, and
      # say what to do next. The scratch directory is removed on every path
      # that does not end in the rename.
      class Run
        # @param repository [Repository]
        # @param paths [Paths] `profile` is the destination
        # @param reporter [Reporter]
        # @param git [#clone]
        def initialize(repository:, paths:, reporter:, git:)
          @repository = repository
          @paths = paths
          @reporter = reporter
          @git = git
        end

        # @param dry_run [Boolean] stop after checking the destination
        # @return [void]
        # @raise [ConfigError, Interrupted]
        def call(dry_run: false)
          Destination.new(path: target).free!
          return preview if dry_run

          place
          announce
        rescue Interrupt
          raise Interrupted, "interrupted; nothing was written to #{target}"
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

        # @return [String] the profile directory
        def target = paths.profile

        # @return [void]
        def preview
          reporter.note("Would clone #{repository.display} into #{target}")
          reporter.note("Dry run: nothing cloned, nothing written")
        end

        # Clones beside the target, proves the clone is a profile, and renames
        # it into place, private to the user as `generate` makes a profile; the scratch directory is gone whichever way it ends.
        #
        # @return [void]
        # @raise [ConfigError]
        def place
          FileUtils.mkdir_p(File.dirname(target))
          scratch = SafePath.scratch_beside(target)
          git.clone(repository, into: scratch)
          ProfileCheck.new(paths: paths.with(profile: scratch)).verify!(repository)
          File.chmod(0o700, scratch)
          File.rename(scratch, target)
          scratch = nil
        rescue SystemCallError => e
          raise ConfigError, "cannot place the profile at #{target}: #{e.message}"
        ensure
          FileUtils.rm_rf(scratch) if scratch
        end

        # @return [void]
        def announce
          reporter.ok("Cloned #{repository.display} into #{target}")
          reporter.note("Next: #{steps.join(", then ")}")
        end

        # @return [Array<String>] the commands that follow a checkout
        def steps
          flag = paths.default_profile? ? "" : " --profile #{Shellwords.escape(target)}"
          ["dota config validate#{flag}", "dota install --dry-run#{flag}", "dota install#{flag}"].map { "`#{it}`" }
        end
      end
    end
  end
end

# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    module Local
      # What every operation on the profile's repository shares: the
      # repository, the reporter, and the refusals that come before git runs.
      class Operation
        # @param paths [Paths] `profile` is the repository
        # @param reporter [Reporter]
        # @param dry_run [Boolean]
        def initialize(paths:, reporter:, dry_run: false)
          @paths = paths
          @reporter = reporter
          @dry_run = dry_run
          @git = ProfileGit.new(directory: paths.profile)
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [Boolean]
        attr_reader :dry_run

        # @return [ProfileGit]
        attr_reader :git

        # @return [void]
        # @raise [ConfigError] when there is no profile, or it is not a git repository of its own
        def repository!
          Sources.new(paths:, reporter:).profile!
          return if git.repository?

          raise ConfigError, "#{paths.profile} is not a git repository; run `git init` there, " \
                             "or fetch the one you already have with `dota local clone REPO`"
        end

        # @return [void]
        # @raise [ConfigError] when the profile has no `origin`
        def origin!
          return if git.origin?

          raise ConfigError, "your profile has no origin; add it with " \
                             "`git -C #{paths.profile.shellescape} remote add origin URL`"
        end

        # @param words [String] a command without `dota`
        # @return [String] the command to type for this profile, in backticks
        def dota(words)
          flag = paths.default_profile? ? "" : " --profile #{paths.profile.shellescape}"
          "`dota #{words}#{flag}`"
        end
      end
    end
  end
end

# frozen_string_literal: true

module Dot
  module Agent
    # What `dota local` does to the profile's repository on this machine once
    # it exists: commit it, push it, pull it. {Generator}, {Publish} and
    # {Checkout} are how it comes to exist.
    #
    # @example
    #   Dot::Agent::Local.commit(paths:, reporter:, message: "Add a skill")
    module Local
      module_function

      # Checks the configuration as `dota config validate` does, then commits
      # every change in the profile.
      #
      # @param paths [Paths] `profile` is the repository
      # @param reporter [Reporter]
      # @param message [String]
      # @param dry_run [Boolean] check, and say what would be committed
      # @return [void]
      # @raise [UsageError] when the message is blank
      # @raise [ConfigError] when the configuration is invalid, or git cannot commit; the dry run refuses the same
      def commit(paths:, reporter:, message: ProfileGit::MESSAGE, dry_run: false)
        Commit.new(paths:, reporter:, dry_run:).call(message:)
      end

      # Pushes the profile's commits to `origin`.
      #
      # @param paths [Paths]
      # @param reporter [Reporter]
      # @param dry_run [Boolean] say what would be pushed; no network
      # @return [void]
      # @raise [ConfigError] when there is no `origin` or no commit, or git cannot push
      def push(paths:, reporter:, dry_run: false) = Push.new(paths:, reporter:, dry_run:).call

      # Brings the profile to the commit `origin` has, or merges the two when
      # only the {SharedFiles} changed here.
      #
      # @param paths [Paths]
      # @param reporter [Reporter]
      # @param dry_run [Boolean] say what would be pulled; no network
      # @return [void]
      # @raise [ConfigError] when the profile has other local changes or no `origin`, or cannot be fast-forwarded
      def pull(paths:, reporter:, dry_run: false) = Pull.new(paths:, reporter:, dry_run:).call
    end
  end
end

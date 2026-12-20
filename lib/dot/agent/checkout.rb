# frozen_string_literal: true

module Dot
  module Agent
    # Brings a personal profile to a new machine: clones the private git
    # repository that holds it into the profile directory, so `dota install`
    # has a configuration to read.
    #
    # It never writes over anything, never prompts for or stores a credential
    # (git uses the user's own), and leaves nothing behind on failure: the
    # clone lands in a hidden scratch directory beside the destination and is
    # renamed into place only once it proves to be a profile.
    #
    # @example
    #   Dot::Agent::Checkout.call(repo: "git@github.com:alan/profile", paths:, reporter:)
    module Checkout
      module_function

      # @param repo [String] anything `git clone` accepts: an SSH or HTTPS URL, or a local path
      # @param paths [Paths] `profile` is where the clone goes
      # @param reporter [Reporter] where progress and the next steps are printed
      # @param dry_run [Boolean] check the destination and say what would be cloned, without
      #   touching the network or the disk
      # @param git [#clone] runs the clone
      # @return [void]
      # @raise [UsageError] when repo is empty or looks like a git option
      # @raise [ConfigError] when the destination is taken, the clone fails, or the
      #   repository is not a profile
      # @raise [Interrupted] when the user interrupts the clone
      def call(repo:, paths:, reporter:, dry_run: false, git: Git.new)
        Run.new(repository: Repository.parse(repo), paths:, reporter:, git:).call(dry_run:)
      end
    end
  end
end

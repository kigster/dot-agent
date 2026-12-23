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
      # @param configured [Boolean] refuse a profile that has no configuration yet
      # @param branch [String, nil] the branch to check out; nil for the repository's default
      # @return [void]
      # @raise [UsageError] when repo is empty or looks like a git option
      # @raise [ConfigError] when the destination is taken, the clone fails, or the
      #   repository is not a profile
      # @raise [Interrupted] when the user interrupts the clone
      def call(repo:, paths:, reporter:, dry_run: false, git: Git.new, configured: true, branch: nil)
        Run.new(repository: Repository.parse(repo), paths:, reporter:, git:, configured:, branch:).call(dry_run:)
      end

      # The address rules `call` applies, for a command that pushes to an
      # address instead of cloning from it.
      #
      # @param text [String] an address as the user typed it
      # @return [Repository] responds to `location` (handed to git unchanged) and `display` (safe to print)
      # @raise [UsageError] when text is blank, starts with `-`, or carries credentials
      def repository(text) = Repository.parse(text)

      # @param paths [Paths] `profile` is a repository somebody cloned
      # @param configured [Boolean] whether the configuration has to be there
      # @return [Array<String>] what keeps it from being a profile, each after "it has"; empty when it is one
      def problems(paths, configured: true) = ProfileCheck.new(paths:).problems(configured:)

      # @param text [String] anything about to be printed
      # @param address [String, Array<String>, nil] addresses text may quote, masked even when mistyped
      # @return [String] text with the userinfo of every URL in it masked
      def redact(text, address: nil) = Credentials.redact(text, address:)

      # @param address [String] one whole address, from a user or a configuration
      # @return [String] address, safe to print
      def mask(address) = Credentials.mask(address)

      # Whether text, given where a directory belongs, reads as an address
      # instead: a URL of any kind, or anything that may carry a password.
      # Made absolute like a path, it would no longer be recognised, and
      # masked, when it is printed.
      #
      # @param text [String]
      # @return [Boolean]
      def address?(text) = text.include?("://") || Credentials.present?(text)

      # @param argv [Array<String>] a command line
      # @return [Array<String>] the addresses in it that carry what may be a secret
      def secrets_in(argv) = Credentials.in_arguments(argv)

      # Runs a cleanup with INT, TERM and HUP ignored, so a second signal cannot cut it short.
      #
      # @yield the cleanup
      # @return [Object] what the block returns
      def shield(&) = Shield.hold(&)
    end
  end
end

# frozen_string_literal: true

module Dot
  module Agent
    # Publishes a freshly generated profile as a PRIVATE repository, so the
    # profile reaches the owner's other machines through `dota checkout`.
    # `dota generate REPO` always publishes: running it is the consent, so
    # nothing is asked.
    #
    # The owner's GitHub account is reached through the `gh` CLI, which keeps
    # its own login: dota never asks for, reads or stores a token. A remote
    # given as an address skips `gh` and is pushed to with plain git, as the
    # user. Nothing is ever created public; there is no flag for it.
    #
    # @example
    #   Dot::Agent::Publish.call(repo: "my-dot-agent-config", paths:, reporter:) do
    #     generator.call
    #   end
    module Publish
      module_function

      # Checks everything that can be checked before anything is written,
      # runs the block that creates the profile, then commits it, creates the
      # repository and pushes. A failure after the commit leaves
      # the profile and its commit in place and names the one command to retry.
      #
      # @param repo [String] a repository name, `owner/name`, or the address of an existing empty repository
      # @param paths [Paths] `profile` is the repository to publish
      # @param reporter [Reporter]
      # @param dry_run [Boolean] check the arguments, run the block as a dry run, say what would happen
      # @yield creates the profile in `paths.profile`; nothing has been written when it runs
      # @return [void]
      # @raise [UsageError] when REPO is wrong, or `gh` is missing or signed out
      # @raise [ConfigError] when `gh` or git cannot do what is asked, or the repository exists
      # @raise [Interrupted] when a signal arrives
      def call(repo:, paths:, reporter:, dry_run: false, &)
        Run.new(plan: Plan.parse(repo:), paths:, reporter:).call(dry_run:, &)
      end
    end
  end
end

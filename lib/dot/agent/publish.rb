# frozen_string_literal: true

module Dot
  module Agent
    # Publishes a freshly generated profile as a PRIVATE repository, so the
    # profile reaches the owner's other machines through `dota checkout`.
    #
    # The owner's GitHub account is reached through the `gh` CLI, which keeps
    # its own login: dota never asks for, reads or stores a token. A remote
    # given as an address skips `gh` and is pushed to with plain git, as the
    # user. Nothing is ever created public; there is no flag for it.
    #
    # @example
    #   Dot::Agent::Publish.call(name: "my-dot-agent-config", remote: nil, paths:, reporter:, prompt:, yes: false) do
    #     generator.call(flow: "curated", next_steps: false)
    #   end
    module Publish
      module_function

      # Checks everything that can be checked before anything is written,
      # runs the block that creates the profile, then commits it, asks, and
      # creates the repository and pushes. A failure after the commit leaves
      # the profile and its commit in place and names the one command to retry.
      #
      # @param name [String] a repository name, or `owner/name`
      # @param remote [String, nil] an address to push to instead of creating a repository on GitHub
      # @param paths [Paths] `profile` is the repository to publish
      # @param reporter [Reporter]
      # @param prompt [#yes?, nil] asks at a terminal; nil when there is none
      # @param yes [Boolean] skip the question
      # @param dry_run [Boolean] check the arguments, run the block as a dry run, say what would happen
      # @yield creates the profile in `paths.profile`; nothing has been written when it runs
      # @return [void]
      # @raise [UsageError] when an argument is wrong, or a question must be asked and there is no terminal
      # @raise [ConfigError] when `gh` or git cannot do what is asked, or the repository exists
      # @raise [Declined] when the answer is no
      # @raise [Interrupted] when a signal arrives
      def call(name:, remote:, paths:, reporter:, prompt:, yes: false, dry_run: false, &)
        Run.new(plan: Plan.parse(name:, remote:), paths:, reporter:, prompt:, yes:).call(dry_run:, &)
      end
    end
  end
end

# frozen_string_literal: true

module Dot
  module Agent
    # Publishes a freshly generated profile as a PRIVATE repository, so the
    # profile reaches the owner's other machines through `dota local clone`.
    # `dota local generate REPO` always publishes. A repository that is missing
    # is created; one that exists gets the profile only when the owner agrees.
    #
    # The owner's GitHub account is reached through the `gh` CLI, which keeps
    # its own login: dota never asks for, reads or stores a token. git reads and
    # pushes, as the user. Nothing is ever created public; there is no flag for
    # it, and a repository that is public already is refused.
    #
    # @example
    #   Dot::Agent::Publish.call(repo: "my-dot-agent-config", paths:, reporter:) do
    #     generator.call
    #   end
    module Publish
      module_function

      # The repository name `dota local generate` uses when none is given.
      #
      # @param env [Hash{String => String}] read for USER
      # @return [String] `dot-agent-<user>`, a valid repository name
      # @raise [UsageError] when USER is unset, or makes no valid name
      def default_repo(env: ENV)
        user = env["USER"].to_s
        raise UsageError, "USER is not set, so REPO has no default; name it: `dota local generate NAME`" if user.empty?

        name = "dot-agent-#{user}"
        return name if Plan.repository_name?(name)

        raise UsageError, "USER is #{user.inspect}, and #{name.inspect} is not a repository name; name it: `dota local generate NAME`"
      end

      # Checks everything that can be checked before anything is written,
      # runs the block that creates the profile, then commits it, creates the
      # repository and pushes. A failure after the commit leaves
      # the profile and its commit in place and names the one command to retry.
      #
      # @param repo [String] a repository name, `owner/name`, or the address of a repository
      # @param paths [Paths] `profile` is the repository to publish
      # @param reporter [Reporter]
      # @param prompt [#yes?, nil] asks at a terminal; nil when there is none
      # @param yes [Boolean] push to a blank repository without asking
      # @param dry_run [Boolean] check the arguments, run the block as a dry run, say what would happen
      # @yield creates the profile in `paths.profile`; nothing has been written when it runs
      # @return [void]
      # @raise [UsageError] when REPO is wrong, or `gh` is missing or signed out
      # @raise [ConfigError] when `gh` or git cannot do what is asked, or the repository is public or a profile already
      # @raise [Interrupted] when a signal arrives
      def call(repo:, paths:, reporter:, prompt: nil, yes: false, dry_run: false, &)
        Run.new(plan: Plan.parse(repo:), paths:, reporter:, consent: Consent.new(reporter:, prompt:, yes:)).call(dry_run:, &)
      end
    end
  end
end

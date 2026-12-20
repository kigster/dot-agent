# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # Everything that can be known before a single file is written: the
      # question can be asked, git can commit, `gh` is signed in and the
      # repository is free. Anything that fails here leaves nothing behind.
      class Preconditions
        # @param plan [Plan]
        # @param github_cli [Gh]
        # @param committer [Committer]
        # @param askable [Boolean] whether a question can be asked, or `-y` was given
        def initialize(plan:, github_cli:, committer:, askable:)
          @plan = plan
          @github_cli = github_cli
          @committer = committer
          @askable = askable
        end

        # @return [String, nil] `owner/name` of the repository to create; nil when pushing to a remote
        # @raise [UsageError] when there is no terminal and no `-y`, or `gh` is not ready
        # @raise [ConfigError] when git has no identity, or the repository already exists
        def check!
          raise UsageError, "publishing asks before it pushes, and there is no terminal to ask on; pass -y to publish without asking" unless askable

          committer.identity!
          plan.github? ? github_slug : nil
        end

        private

        # @return [Plan]
        attr_reader :plan

        # @return [Gh]
        attr_reader :github_cli

        # @return [Committer]
        attr_reader :committer

        # @return [Boolean]
        attr_reader :askable

        # @return [String] `owner/name`, known to be free
        # @raise [ConfigError] when it exists
        def github_slug
          github_cli.signed_in!
          (plan.owner ? plan.name : "#{github_cli.login}/#{plan.name}").tap do |slug|
            next unless github_cli.exists?(slug)

            raise ConfigError, "#{slug} already exists on GitHub; use `dota checkout <url>` to fetch it. Nothing was changed"
          end
        end
      end
    end
  end
end

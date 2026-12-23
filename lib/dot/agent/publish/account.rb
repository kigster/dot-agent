# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # Who `gh` acts as: the usual reason why it cannot create a repository
      # that belongs to somebody else.
      class Account
        # @return [Array<String>] variables whose token `gh` uses instead of its own login
        TOKENS = %w[GH_TOKEN GITHUB_TOKEN].freeze

        # @param github_cli [Gh]
        # @param env [Hash{String => String}] read for {TOKENS}; no value is ever printed
        def initialize(github_cli:, env: ENV)
          @github_cli = github_cli
          @env = env
        end

        # @param slug [String]
        # @return [String] what to check when `gh` could not create slug
        def advice(slug)
          login = github_cli.login
          owner = slug.split("/").first
          who = "gh is signed in as #{login}#{" (#{token})" if token}"
          return who if login.casecmp?(owner)

          "#{who}, and the repository would belong to #{owner}. Switch with `gh auth switch`, or name one of yours: `dota local generate #{login}/#{slug.split("/").last}`"
        rescue ConfigError, UsageError => e
          [e.message, token].compact.join("; ")
        end

        # @return [String, nil] which variable overrides the login of `gh`
        def token
          name = TOKENS.find { !env[it].to_s.empty? }
          "#{name} is set, and gh uses it instead of its own login" if name
        end

        private

        # @return [Gh]
        attr_reader :github_cli

        # @return [Hash{String => String}]
        attr_reader :env
      end
    end
  end
end

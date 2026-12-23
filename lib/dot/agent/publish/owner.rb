# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # Whose repository a bare NAME is: the GitHub username in git's
      # configuration, or else the account `gh` is signed in as. `user.name` and
      # `user.email` say who writes commits, and are never read for this.
      class Owner
        # @return [Array<String>] the settings that hold it, GitHub's own first
        KEYS = %w[github.user user.username].freeze

        # @param github_cli [Gh]
        # @param git [Git]
        # @param env [Hash{String => String}] read for a token `gh` would use
        def initialize(github_cli:, git: Git.new, env: ENV)
          @github_cli = github_cli
          @git = git
          @env = env
        end

        # @param name [String] the repository, for the message
        # @return [String]
        # @raise [UsageError] when nothing says who the user is on GitHub, or git's setting cannot be a username
        def of(name)
          configured(name) || signed_in(name)
        end

        private

        # @return [Gh]
        attr_reader :github_cli

        # @return [Git]
        attr_reader :git

        # @return [Hash{String => String}]
        attr_reader :env

        # @param name [String]
        # @return [String, nil]
        # @raise [UsageError]
        def configured(name)
          KEYS.each do |key|
            value = git.call("config", "--get", key).out.strip
            next if value.empty?
            return value if Plan.owner?(value)

            raise UsageError, unknown("`git config #{key}` is #{value.inspect}, which is no GitHub username", name)
          end
          nil
        end

        # @param name [String]
        # @return [String]
        # @raise [UsageError]
        def signed_in(name)
          login = github_cli.login
          return login if Plan.owner?(login)

          raise UsageError, unknown("gh answered #{login.inspect}", name)
        rescue ConfigError => e
          raise UsageError, unknown([e.message, Account.new(github_cli:, env:).token].compact.join("; "), name)
        rescue UsageError => e
          raise if e.message.start_with?(UNKNOWN)

          raise UsageError, unknown(e.message, name)
        end

        # @return [String]
        UNKNOWN = "cannot tell your GitHub username"
        private_constant :UNKNOWN

        # @param cause [String]
        # @param name [String]
        # @return [String]
        def unknown(cause, name)
          "#{UNKNOWN}: #{cause}\nname the repository as USER/REPO: `dota local generate USER/#{name}`, " \
            "or settle it for good with `git config --global github.user USER`"
        end
      end
    end
  end
end

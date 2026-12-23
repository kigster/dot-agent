# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # The GitHub CLI, driven as the user. It keeps its own login: dota never
      # sees, asks for or stores a token. Every call is an argument list.
      class Gh
        # @return [Regexp] what `gh repo view` says about a repository that is not there, and nothing broader:
        #   any other "not found" (a missing user, a bad host) is an error, not permission to create
        NOT_FOUND = %r{Could not resolve to a Repository with the name|HTTP 404: Not Found \(https://[^/\s]+/(?:api/v3/)?repos/}

        # The one host an address on GitHub names. Without it `gh` asks the
        # host in `GH_HOST`, or its own default, about a repository of the same name.
        #
        # @return [String]
        HOST = "github.com"

        # @param command [Command] runs `gh`
        def initialize(command: Command.new)
          @command = command
        end

        # @return [String] the account `gh` is signed in as
        # @raise [UsageError] when `gh` is not installed
        # @raise [ConfigError] when `gh` cannot say
        def login
          result = run("api", "user", "--hostname", HOST, "--jq", ".login")
          return result.out.strip if result.success? && !result.out.strip.empty?

          raise ConfigError, "cannot read your GitHub login from gh (#{result.detail}); run `gh auth login`"
        end

        # @param slug [String] `owner/name`
        # @return [String, nil] `PUBLIC`, `PRIVATE` or `INTERNAL`; nil when there is no repository this account can see
        # @raise [UsageError] when `gh` is not installed
        # @raise [ConfigError] when `gh` fails for any reason other than the repository being absent
        def visibility(slug)
          result = run("repo", "view", "#{HOST}/#{slug}", "--json", "visibility", "--jq", ".visibility")
          return if !result.success? && NOT_FOUND.match?(result.detail)
          return result.out.strip if result.success? && !result.out.strip.empty?

          raise ConfigError, "cannot check whether #{slug} exists: #{result.detail}"
        end

        # Creates the PRIVATE repository, blank; git pushes to it. There is no
        # argument for visibility: it is never anything else.
        #
        # @param slug [String] `owner/name`
        # @return [Result]
        # @raise [UsageError] when `gh` is not installed
        def create(slug) = run(*create_arguments(slug))

        # @param slug [String]
        # @return [Array<String>] what {#create} runs after `gh`, also printed as the way to retry
        def create_arguments(slug) = ["repo", "create", "#{HOST}/#{slug}", "--private"]

        private

        # @return [Command]
        attr_reader :command

        # @overload run(*arguments)
        #   @param arguments [Array<String>] everything after `gh`
        # @return [Result]
        # @raise [UsageError] when `gh` is not installed
        def run(*)
          command.call("gh", *)
        rescue Missing
          raise UsageError, "publishing needs the GitHub CLI (gh), which is not installed: " \
                            "see https://cli.github.com, run `gh auth login`, then try again"
        end
      end
    end
  end
end

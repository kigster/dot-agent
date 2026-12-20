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

        # @param command [Command] runs `gh`
        def initialize(command: Command.new)
          @command = command
        end

        # @return [void]
        # @raise [UsageError] when `gh` is not installed or not signed in, with the way to fix it
        def signed_in!
          result = run("auth", "status")
          return if result.success?

          raise UsageError, "gh is not signed in to GitHub (#{result.detail}); run `gh auth login`, then try again"
        end

        # @return [String] the account `gh` is signed in as
        # @raise [ConfigError] when `gh` cannot say
        def login
          result = run("api", "user", "--jq", ".login")
          raise ConfigError, "cannot read your GitHub login from gh: #{result.detail}" unless result.success? && !result.out.strip.empty?

          result.out.strip
        end

        # @param slug [String] `owner/name`
        # @return [Boolean] whether the repository exists
        # @raise [ConfigError] when `gh` fails for any reason other than the repository being absent
        def exists?(slug)
          result = run("repo", "view", slug, "--json", "url")
          return true if result.success?
          return false if NOT_FOUND.match?(result.detail)

          raise ConfigError, "cannot check whether #{slug} exists: #{result.detail}"
        end

        # Creates the PRIVATE repository, wires `origin` to it and pushes. There
        # is no argument for visibility: it is never anything else.
        #
        # @param slug [String] `owner/name`
        # @param directory [String] the local repository
        # @return [Result]
        def create(slug, directory)
          run(*create_arguments(slug, directory))
        end

        # @param slug [String]
        # @param directory [String]
        # @return [Array<String>] what `create` runs after `gh`, also printed as the way to retry
        def create_arguments(slug, directory)
          ["repo", "create", slug, "--private", "--source", directory, "--remote", "origin", "--push"]
        end

        # @param slug [String]
        # @return [String, nil] the repository's URL, nil when `gh` cannot say
        def url(slug)
          result = run("repo", "view", slug, "--json", "url", "--jq", ".url")
          result.out.strip if result.success? && !result.out.strip.empty?
        end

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

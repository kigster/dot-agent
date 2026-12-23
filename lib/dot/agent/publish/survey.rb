# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # Finds out what REPO is before a single file is written: missing,
      # blank, or in use. Only `gh` knows whether a repository is public, and
      # one that is gets no profile.
      class Survey
        # @param github_cli [Gh]
        # @param contents [Contents]
        # @param route [Route]
        def initialize(github_cli:, contents:, route:)
          @github_cli = github_cli
          @contents = contents
          @route = route
        end

        # @param remote [Checkout::Repository]
        # @return [Target]
        # @raise [ConfigError] when the repository is public, or cannot be read
        def call(remote)
          slug = route.slug(remote)
          slug ? on_github(slug, remote) : elsewhere(remote)
        end

        private

        # @return [Gh]
        attr_reader :github_cli

        # @return [Contents]
        attr_reader :contents

        # @return [Route]
        attr_reader :route

        # @param slug [String]
        # @param remote [Checkout::Repository]
        # @return [Target]
        def on_github(slug, remote)
          begin
            visibility = github_cli.visibility(slug)
          rescue UsageError, ConfigError => e
            return doubtful(slug, remote, e.message)
          end
          return unseen(slug, remote) unless visibility

          private!(slug, visibility)
          seen(slug, remote)
        end

        # @param slug [String]
        # @param remote [Checkout::Repository]
        # @return [Target]
        # @raise [ConfigError] when `gh` sees the repository and git cannot read it
        def seen(slug, remote)
          target = Target.new(slug:, remote:, private: true)
          target.with(occupant: contents.read(remote))
        rescue Unreachable => e
          https = "\nwithout an ssh key, name it as #{target.over_https}" if target.over_https
          raise ConfigError, "#{e.message}\n#{slug} exists on GitHub#{https}\nNothing was changed"
        end

        # `gh` shows everyone a public repository. One it does not see, and git
        # can read, is private and belongs to another account.
        #
        # @param slug [String]
        # @param remote [Checkout::Repository]
        # @return [Target]
        def unseen(slug, remote)
          Target.new(slug:, remote:, private: true, occupant: contents.read(remote))
        rescue Unreachable
          Target.new(slug:, remote:, missing: true)
        end

        # @param slug [String]
        # @param remote [Checkout::Repository]
        # @param doubt [String] why `gh` did not answer
        # @return [Target]
        # @raise [ConfigError] when git cannot read the repository either
        def doubtful(slug, remote, doubt)
          Target.new(slug:, remote:, doubt: "gh did not answer: #{doubt}", occupant: contents.read(remote))
        rescue Unreachable => e
          raise ConfigError, "#{e.message}\nif it does not exist, dota creates it through gh, and gh did not answer: #{doubt}\nNothing was changed"
        end

        # @param remote [Checkout::Repository]
        # @return [Target]
        # @raise [ConfigError]
        def elsewhere(remote)
          doubt = "only GitHub can be asked, through gh" unless route.local?(remote)
          Target.new(remote:, doubt:, occupant: contents.read(remote))
        rescue Unreachable => e
          raise ConfigError, "#{e.message}\ndota creates repositories on github.com only; create this one, then try again. Nothing was changed"
        end

        # @param slug [String]
        # @param visibility [String]
        # @return [void]
        # @raise [ConfigError] when it is public, or open to a whole enterprise
        def private!(slug, visibility)
          return if visibility == "PRIVATE"

          raise ConfigError, "#{slug} is #{visibility}, and a profile is private. Nothing was changed. To make it private, run: " \
                             "gh repo edit #{Gh::HOST}/#{slug} --visibility private --accept-visibility-change-consequences"
        end
      end
    end
  end
end

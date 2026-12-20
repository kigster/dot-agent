# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    module Publish
      # How to finish a publication that did not finish: the one command to
      # run, worked out from what is on disk and, for a repository, on GitHub.
      class Recovery
        # @param plan [Plan]
        # @param directory [String] the committed profile
        # @param github_cli [Gh]
        # @param pusher [Pusher]
        def initialize(plan:, directory:, github_cli:, pusher:)
          @plan = plan
          @directory = directory
          @github_cli = github_cli
          @pusher = pusher
        end

        # Asks git whether `origin` is set, so it must not run while a signal
        # is being turned into a message; {#hint} is for that.
        #
        # @param slug [String, nil] `owner/name` of the GitHub repository
        # @param repository_exists [Boolean] whether it exists now, so creating it again would fail
        # @return [String] the one command that publishes the committed profile
        def command(slug, repository_exists: false)
          return push if pusher.origin?(directory)
          return "#{add_origin(%("$(gh repo view #{slug} --json url --jq .url)"))} && #{push}" if plan.github? && repository_exists
          return "gh #{github_cli.create_arguments(slug, directory).shelljoin}" if plan.github?

          "#{add_origin(plan.remote.display.shellescape)} && #{push}"
        end

        # What to say when a signal ends the run and nothing may be spawned to
        # find out how far it got.
        #
        # @param slug [String, nil]
        # @return [String]
        def hint(slug)
          if plan.github?
            "To publish it, run `gh #{github_cli.create_arguments(slug, directory).shelljoin}`. If gh had already created " \
              "the repository, run `#{add_origin(%("$(gh repo view #{slug} --json url --jq .url)"))}` (skip it if origin is set) " \
              "and then `#{push}`"
          else
            "To publish it, run `#{add_origin(plan.remote.display.shellescape)}` (skip it if origin is set) and then `#{push}`"
          end
        end

        private

        # @return [Plan]
        attr_reader :plan

        # @return [String]
        attr_reader :directory

        # @return [Gh]
        attr_reader :github_cli

        # @return [Pusher]
        attr_reader :pusher

        # @return [String]
        def push = "git -C #{directory.shellescape} push -u origin HEAD"

        # @param address [String] already escaped for a shell
        # @return [String]
        def add_origin(address) = "git -C #{directory.shellescape} remote add origin #{address}"
      end
    end
  end
end

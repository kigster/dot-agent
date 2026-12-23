# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    module Publish
      # How to finish a publication that did not finish: the one command to
      # run, worked out from what is on disk and, for a repository, on GitHub.
      class Recovery
        # @param target [Target] as it is now: not missing once the repository was created
        # @param directory [String] the committed profile
        # @param github_cli [Gh]
        # @param pusher [Pusher]
        def initialize(target:, directory:, github_cli:, pusher:)
          @target = target
          @directory = directory
          @github_cli = github_cli
          @pusher = pusher
        end

        # Asks git whether `origin` is set, so it must not run while a signal
        # is being turned into a message; {#hint} is for that.
        #
        # @return [String] the one command that publishes the committed profile
        def command
          [(create if target.missing), (add_origin unless pusher.origin?(directory)), push].compact.join(" && ")
        end

        # @return [String, nil] the same over https, for somebody without an ssh key; nil when that is no
        #   alternative, or `origin` is not set yet
        def over_https
          return if target.missing || target.over_https.nil? || !pusher.origin?(directory)

          "git -C #{directory.shellescape} remote set-url origin #{target.over_https} && #{push}"
        end

        # What to say when a signal ends the run and nothing may be spawned to
        # find out how far it got.
        #
        # @return [String]
        def hint
          creation = "`#{create}` (skip it if the repository is there), " if target.missing
          "To publish it, run #{creation}`#{add_origin}` (skip it if origin is set) and then `#{push}`"
        end

        private

        # @return [Target]
        attr_reader :target

        # @return [String]
        attr_reader :directory

        # @return [Gh]
        attr_reader :github_cli

        # @return [Pusher]
        attr_reader :pusher

        # @return [String]
        def create = "gh #{github_cli.create_arguments(target.slug).shelljoin}"

        # @return [String]
        def push
          at = "git -C #{directory.shellescape}"
          return "#{at} push -u origin HEAD" unless target.occupant

          "#{at} branch -m #{target.occupant.branch.shellescape} && #{at} push -u #{target.occupant.lease.shellescape} origin HEAD"
        end

        # @return [String]
        def add_origin = "git -C #{directory.shellescape} remote add origin #{target.display.shellescape}"
      end
    end
  end
end

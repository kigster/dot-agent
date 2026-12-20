# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # Pushes the committed profile to an address, as the user: their SSH
      # agent, their credential helper. dota passes no protocol setting and
      # stores no secret.
      class Pusher
        # @param git [Git] runs `git`
        def initialize(git: Git.new)
          @git = git
        end

        # @param directory [String] the profile
        # @return [Boolean] whether `origin` is already set
        def origin?(directory) = git.call("-C", directory, "remote", "get-url", "origin").success?

        # @param directory [String] the profile
        # @param remote [Checkout::Repository]
        # @return [Result] of the push; `origin` is added first
        def push(directory, remote)
          added = git.call("-C", directory, "remote", "add", "origin", remote.location)
          return added unless added.success?

          git.call(*push_arguments(directory))
        end

        # @param directory [String]
        # @return [Array<String>] the push, also printed as the way to retry
        def push_arguments(directory) = ["-C", directory, "push", "--quiet", "-u", "origin", "HEAD"]

        private

        # @return [Git]
        attr_reader :git
      end
    end
  end
end

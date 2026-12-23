# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # Pushes the committed profile to an address, as the user: their SSH
      # agent, their credential helper. dota passes no protocol setting and
      # stores no secret.
      class Pusher
        # @param git [Git] runs `git`
        # @param route [Route]
        def initialize(git: Git.new, route: Route.new(git:))
          @git = git
          @route = route
        end

        # @param directory [String] the profile
        # @return [Boolean] whether `origin` is already set
        def origin?(directory) = git.call("-C", directory, "remote", "get-url", "origin").success?

        # @param directory [String] the profile
        # @param remote [Checkout::Repository]
        # @param occupant [Occupant, nil] what the push replaces; the profile then takes the name of its branch
        # @raise [ConfigError] when git would push somewhere else
        # @return [Result] of the push; `origin` is added first, unless it is this address already
        def push(directory, remote, occupant: nil)
          unless git.call("-C", directory, "config", "--get", "remote.origin.url").out.strip == remote.location
            added = git.call("-C", directory, "remote", "add", "origin", remote.location)
            return added unless added.success?
          end

          route.verify!(remote, directory:)
          if occupant
            renamed = git.call("-C", directory, "branch", "-m", occupant.branch)
            return renamed unless renamed.success?
          end
          git.call("-C", directory, "push", "--quiet", "-u", *occupant&.lease, "origin", "HEAD")
        end

        private

        # @return [Git]
        attr_reader :git

        # @return [Route]
        attr_reader :route
      end
    end
  end
end

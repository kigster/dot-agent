# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # What is in the profile directory before a run: nothing, so a profile is
      # generated there, or a profile that is published as it is, such as the
      # one an earlier run could not push. Anything else is refused.
      class Standing
        # @param paths [Paths] `profile` is the directory
        # @param reporter [Reporter]
        # @param git [ProfileGit]
        def initialize(paths:, reporter:, git: ProfileGit.new(directory: paths.profile))
          @paths = paths
          @reporter = reporter
          @git = git
          @free = NewDirectory.new(paths.profile).free?
        end

        # @return [Boolean] whether there is no profile yet
        def free? = @free

        # @return [Boolean] whether a profile is there and has an `origin`
        def origin? = !free? && git.origin?

        # @return [void]
        # @raise [ConfigError] when something other than a committed profile is there
        def check!
          return if free?

          unless !File.symlink?(paths.profile) && git.repository? && Checkout.problems(paths, configured: false).empty?
            raise ConfigError, "#{label} already exists; generate never writes over it. Move it aside, or pass a DIRECTORY for a new one"
          end
          raise ConfigError, "the profile in #{label} has no commit to publish; run `dota local commit` first" unless git.head
        end

        # A profile that has an `origin` goes there and nowhere else.
        #
        # @param remote [Checkout::Repository]
        # @return [Checkout::Repository] the address the profile has for it
        # @raise [ConfigError] when `origin` is another repository
        def settle(remote)
          return remote unless origin?

          origin = Checkout.repository(git.origin_address)
          return origin if same?(origin.location, remote.location)

          raise ConfigError, "the profile in #{label} has another origin, #{origin.display}; `dota local push` sends it there. " \
                             "To start a new one, move it aside, or pass a DIRECTORY. Nothing was changed"
        end

        # Says what a push of a profile somebody worked in leaves out, and what in it looks like a secret.
        #
        # @return [void]
        # @raise [ConfigError] when git cannot tell
        def report
          return if free?

          reporter.note("#{label} is a profile already, so it is published as it is")
          reporter.warn("changes that are not committed stay here; commit them with `dota local commit`") if git.changed?
          Suspects.new(paths:, reporter:).in_unpushed?(git)
        end

        # @param target [Target] a repository that holds a profile
        # @return [void]
        # @raise [ConfigError] when that is not this profile, as it is here
        def published!(target)
          if git.ancestor?(target.occupant.commit, "HEAD")
            return reporter.ok("#{label} is published to #{target.display} already; `dota local push` and `dota local pull` keep them the same")
          end

          pull = " When it is this one with newer commits, run `dota local pull`." if git.origin?
          raise ConfigError, "#{target.display} holds a profile with commits that #{label} does not have, so yours is not published there.#{pull} " \
                             "To use the one there, move #{label} aside and run this again. Nothing was changed"
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [ProfileGit]
        attr_reader :git

        # @return [String]
        def label = Sources.label(paths)

        # @param one [String] an address
        # @param other [String]
        # @return [Boolean] whether both name one repository
        def same?(one, other)
          return true if one == other

          slug = Plan.slug(one)
          !slug.nil? && slug.casecmp?(Plan.slug(other).to_s)
        end
      end
    end
  end
end

# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    module Publish
      # One publication: what REPO is, whether the owner agrees, the block that
      # creates the profile, the commit, the push, the way on. Whatever fails after
      # the commit leaves the profile and its commit where they are, and the
      # message names the one command that finishes the job.
      class Run
        # @param plan [Plan]
        # @param paths [Paths] `profile` is the repository to publish
        # @param reporter [Reporter]
        # @param github_cli [Gh]
        # @param committer [Committer]
        # @param pusher [Pusher]
        # @param contents [Contents]
        # @param consent [Consent]
        # @param owner [Owner]
        # @param route [Route]
        # @param env [Hash{String => String}] read for a token `gh` would use
        def initialize(plan:, paths:, reporter:, consent:, github_cli: Gh.new, committer: Committer.new, pusher: Pusher.new,
                       contents: Contents.new(paths:), owner: Owner.new(github_cli:), route: Route.new, env: ENV)
          @plan = plan
          @paths = paths
          @reporter = reporter
          @github_cli = github_cli
          @committer = committer
          @pusher = pusher
          @contents = contents
          @consent = consent
          @owner = owner
          @route = route
          @env = env
          @standing = Standing.new(paths:, reporter:)
        end

        # @param dry_run [Boolean]
        # @yield creates the profile
        # @return [void]
        # @raise [UsageError, ConfigError, Interrupted]
        def call(dry_run: false, &)
          return preview(&) if dry_run

          case before_commit { prepare(&) }
          when :declined then reporter.note("nothing was created, cloned or pushed")
          when :clone then Checkout.call(repo: target.remote.location, paths:, reporter:, configured: false, branch: target.occupant.branch)
          when :prepared
            after_commit do
              describe(summarize)
              publish
              announce
            end
          end
        end

        private

        # @yield creates the profile
        # @return [Symbol] what comes next: `:prepared` to publish, `:clone`, `:declined` when the owner
        #   gave up, `:published` when there is nothing to do
        def prepare(&)
          standing.check!
          committer.identity! if standing.free?
          remote = standing.settle(address)
          route.verify!(remote, directory: (directory if standing.origin?))
          @target = Survey.new(github_cli:, contents:, route:).call(remote)
          return meet_profile if target.profile?

          standing.report
          return :declined unless consent.given?(target)

          generate(&) if standing.free?
          :prepared
        end

        # @return [Checkout::Repository]
        # @raise [UsageError] when REPO is a name without an owner, and nothing says who the user is on GitHub
        def address = plan.address { owner.of(it) }

        # @return [Symbol]
        # @raise [ConfigError] when another profile is in the directory
        def meet_profile
          return consent.clone?(target) ? :clone : :declined if standing.free?

          standing.published!(target)
          :published
        end

        # @yield creates the profile
        # @return [void]
        def generate
          destination = NewDirectory.new(directory)
          yield
          commit_or_undo(destination)
        end

        # A profile that cannot be committed is taken back, so the same
        # command can be run again instead of being refused as "already exists".
        #
        # @param destination [NewDirectory] the profile directory as it was before the run
        # @return [void]
        # @raise [ConfigError] saying the profile was removed
        def commit_or_undo(destination)
          committer.commit(directory)
        rescue ConfigError => e
          destination.remove
          raise ConfigError, "#{e.message}\nnothing was published, and the generated profile was removed so the same command can be run again"
        rescue SignalException
          destination.remove
          raise
        end

        # @yield the steps before anything is published
        # @return [Object] what the block returns
        # @raise [Interrupted]
        def before_commit
          yield
        rescue SignalException
          raise Interrupted, "interrupted before anything was published; nothing is left behind"
        end

        # A signal after the commit becomes {Interrupted}, which says where the
        # profile is and how to go on. It spawns nothing: the message is text.
        #
        # @yield the steps from the commit to the last line printed
        # @return [Object] what the block returns
        # @raise [Interrupted]
        def after_commit
          yield
        rescue SignalException
          raise Interrupted, "interrupted; the profile is committed in #{label} and may not be published. #{recovery.hint}"
        end

        # @return [Plan]
        attr_reader :plan

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [Gh]
        attr_reader :github_cli

        # @return [Committer]
        attr_reader :committer

        # @return [Pusher]
        attr_reader :pusher

        # @return [Route]
        attr_reader :route

        # @return [Owner]
        attr_reader :owner

        # @return [Standing]
        attr_reader :standing

        # @return [Contents]
        attr_reader :contents

        # @return [Consent]
        attr_reader :consent

        # @return [Hash{String => String}]
        attr_reader :env

        # @return [Target] where the profile goes; known once {#prepare} has looked
        attr_reader :target

        # @return [Recovery]
        def recovery = Recovery.new(target:, directory:, github_cli:, pusher:)

        # @return [String] the local profile
        def directory = paths.profile

        # @return [String] the profile as the owner knows it, `~/…` under $HOME
        def label = Sources.label(paths)

        # @yield creates the profile as a dry run
        # @return [void]
        def preview
          standing.check!
          remote = standing.settle(address)
          route.verify!(remote, directory:) if standing.origin?
          standing.free? ? yield : reporter.note("#{label} is a profile already, so it is published as it is")
          reporter.note("dry run: nothing committed, created or pushed, and the repository was not looked at")
          reporter.note("would #{"commit the profile as #{Committer::MESSAGE.inspect}, then " if standing.free?}push it to #{remote.display}: " \
                        "#{outcomes(on_github: !Plan.slug(remote.location).nil?)}")
        end

        # @param on_github [Boolean]
        # @return [String] what depends on what REPO turns out to be
        def outcomes(on_github:)
          [("created on GitHub, private, when it does not exist" if on_github), "after asking you when it is blank or not a profile",
           (standing.free? ? "cloned instead, after asking you, when it is a profile" : "left alone when it is a profile"),
           ("refused when it is public" if on_github)].compact.join("; ")
        end

        # @return [Summary]
        def summarize
          action = :create if target.missing
          action ||= target.occupant ? :overwrite : :push
          Summary.new(destination: target.display, action:, files: committer.file_count(directory),
                      branch: target.occupant&.branch || committer.branch(directory), directory: label)
        end

        # Says what was committed and where it goes.
        #
        # @param summary [Summary]
        # @return [void]
        def describe(summary)
          reporter.ok("committed the profile in #{label}") if standing.free?
          summary.lines.each { reporter.note(it) }
        end

        # @return [void]
        # @raise [ConfigError] saying how far it got, and the command that finishes it
        def publish
          to_create = target.missing
          result = deliver
          return if result.success?

          @target = target.created if target.missing && exists_now?
          raise ConfigError, [
            "publishing failed: #{result.detail}",
            (Account.new(github_cli:, env:).advice(target.slug) if target.missing),
            ("#{target.slug} exists on GitHub now, and your profile is not in it yet" if to_create && !target.missing),
            "the profile is committed in #{label} and nothing else changed here. To retry: #{recovery.command}",
            recovery.over_https&.then { "without an ssh key on GitHub, push over https: #{it}" }
          ].compact.join("\n")
        end

        # Creates the repository when it is missing, and pushes.
        #
        # @return [Result] of the step that failed, or of the push
        def deliver
          if target.missing
            creation = github_cli.create(target.slug)
            return creation unless creation.success?

            @target = target.created
          end
          pusher.push(directory, target.remote, occupant: target.occupant)
        end

        # @return [Boolean] whether the repository is there after a failure to create it; false when that cannot be told
        def exists_now?
          !github_cli.visibility(target.slug).nil?
        rescue ConfigError
          false
        end

        # @return [void]
        def announce
          reporter.ok("published the profile to #{target.display}#{" (private)" if target.private}")
          reporter.note("on another machine: `dota local clone #{target.display}`")
          reporter.say
          reporter.note("next: #{next_step}")
        end

        # @return [String] the command that comes next, and what for
        def next_step
          flag = paths.default_profile? ? "" : " --profile #{directory.shellescape}"
          return "`dota install#{flag}`" if File.exist?(paths.config_file)

          "`dota configure#{flag}`, to choose what the profile installs"
        end
      end
    end
  end
end

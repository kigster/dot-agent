# frozen_string_literal: true

require "shellwords"

module Dot
  module Agent
    module Publish
      # One publication: preconditions, the block that creates the profile,
      # the commit, the question, the push, the way on. Whatever fails after
      # the commit leaves the profile and its commit where they are, and the
      # message names the one command that finishes the job.
      class Run
        # @param plan [Plan]
        # @param paths [Paths] `profile` is the repository to publish
        # @param reporter [Reporter]
        # @param prompt [#yes?, nil]
        # @param yes [Boolean]
        # @param github_cli [Gh]
        # @param committer [Committer]
        # @param pusher [Pusher]
        def initialize(plan:, paths:, reporter:, prompt:, yes:, github_cli: Gh.new, committer: Committer.new, pusher: Pusher.new)
          @plan = plan
          @paths = paths
          @reporter = reporter
          @prompt = prompt
          @yes = yes
          @github_cli = github_cli
          @committer = committer
          @pusher = pusher
        end

        # @param dry_run [Boolean]
        # @yield creates the profile
        # @return [void]
        # @raise [UsageError, ConfigError, Declined, Interrupted]
        def call(dry_run: false, &)
          return preview(&) if dry_run

          slug = before_commit { prepare(&) }
          after_commit(slug) do
            confirm(summarize(slug), slug)
            publish(slug)
            announce(slug)
          end
        end

        private

        # @yield creates the profile
        # @return [String, nil] the repository to create, nil when pushing to a remote
        def prepare
          slug = Preconditions.new(plan:, github_cli:, committer:, askable: yes || !prompt.nil?).check!
          existed = File.exist?(directory)
          yield
          commit_or_undo(existed)
          slug
        end

        # A profile that cannot be committed is taken back, so the same
        # command can be run again instead of being refused as "already exists".
        #
        # @param existed [Boolean] whether the profile directory was there, empty, before the run
        # @return [void]
        # @raise [ConfigError] saying the profile was removed
        def commit_or_undo(existed)
          committer.commit(directory)
        rescue ConfigError => e
          Rollback.new(directory:, existed:).call
          raise ConfigError, "#{e.message}\nnothing was published, and the generated profile was removed so the same command can be run again"
        rescue SignalException
          Rollback.new(directory:, existed:).call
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
        # @param slug [String, nil]
        # @yield the steps from the question to the last line printed
        # @return [Object] what the block returns
        # @raise [Interrupted]
        def after_commit(slug)
          yield
        rescue SignalException
          raise Interrupted, "interrupted; the profile is committed in #{label} and may not be published. #{recovery.hint(slug)}"
        end

        # @return [Plan]
        attr_reader :plan

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [#yes?, nil]
        attr_reader :prompt

        # @return [Boolean]
        attr_reader :yes

        # @return [Gh]
        attr_reader :github_cli

        # @return [Committer]
        attr_reader :committer

        # @return [Pusher]
        attr_reader :pusher

        # @return [Recovery]
        def recovery = Recovery.new(plan:, directory:, github_cli:, pusher:)

        # @return [String] the local profile
        def directory = paths.profile

        # @return [String] the profile as the owner knows it, `~/…` under $HOME
        def label = Sources::Labels.new(work: paths.work, home: paths.home).tilde(directory)

        # @yield creates the profile as a dry run
        # @return [void]
        def preview
          yield
          reporter.note("dry run: no commit, no network, no `gh` call")
          reporter.note("would commit the profile as #{Committer::MESSAGE.inspect}, then #{plan.github? ? github_intent : remote_intent}")
        end

        # @return [String]
        def github_intent
          "create the private GitHub repository #{plan.name} " \
            "#{"under your signed-in account " unless plan.owner}and push"
        end

        # @return [String]
        def remote_intent = "push it to #{plan.remote.display}"

        # @param slug [String, nil]
        # @return [Summary]
        def summarize(slug)
          Summary.new(destination: slug || plan.remote.display, github: plan.github?, files: committer.file_count(directory),
                      branch: committer.branch(directory), directory: label)
        end

        # Shows the plan, and asks unless -y.
        #
        # @param summary [Summary]
        # @param slug [String, nil]
        # @return [void]
        # @raise [Declined]
        def confirm(summary, slug)
          reporter.ok("committed the profile in #{label}")
          summary.lines.each { reporter.note(it) }
          return if yes || prompt.yes?(summary.question, default: false)

          raise Declined, "not published: the profile stays in #{label}, committed. To publish it later: #{recovery.command(slug)}"
        end

        # @param slug [String, nil]
        # @return [void]
        # @raise [ConfigError]
        def publish(slug)
          result = plan.github? ? github_cli.create(slug, directory) : pusher.push(directory, plan.remote)
          return if result.success?

          exists = repository_exists?(slug)
          raise ConfigError, "publishing failed: #{result.detail}\n" \
                             "the profile is committed in #{label} and nothing else changed here. " \
                             "#{"#{slug} exists, so retry by pushing to it, not by creating it. " if exists}" \
                             "To retry: #{recovery.command(slug, repository_exists: exists)}"
        end

        # @param slug [String, nil]
        # @return [Boolean] whether the GitHub repository exists now; false when that cannot be told
        def repository_exists?(slug)
          plan.github? && github_cli.exists?(slug)
        rescue ConfigError
          false
        end

        # @param slug [String, nil]
        # @return [void]
        def announce(slug)
          where = slug || plan.remote.display
          reporter.ok("published the profile to #{where}#{" (private)" if plan.github?}")
          reporter.say
          reporter.note("next: #{next_steps.join(", then ")}")
          reporter.note("on another machine: #{checkout_step(slug)}")
        end

        # @return [Array<String>]
        def next_steps
          flag = paths.default_profile? ? "" : " --profile #{directory.shellescape}"
          ["dota configure#{flag}", "dota install#{flag} --dry-run", "dota install#{flag}"].map { "`#{it}`" }
        end

        # @param slug [String, nil]
        # @return [String] how another machine fetches this profile
        def checkout_step(slug)
          address = plan.github? ? github_cli.url(slug) : plan.remote.display
          "`dota checkout #{address || "URL"}`#{" (URL: see `gh repo view #{slug}`)" unless address}"
        end
      end
    end
  end
end

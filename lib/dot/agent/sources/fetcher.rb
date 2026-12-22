# frozen_string_literal: true

require "fileutils"
require "tmpdir"

module Dot
  module Agent
    class Sources
      # Gets a source's contents into the staging directory: a clone or a
      # `git pull` for a repository, one run of its command for a command or
      # framework source.
      class Fetcher
        # @param reporter [Reporter]
        # @param runner [Runner]
        # @param labels [Labels]
        # @param dry_run [Boolean]
        # @param executables [Boolean] false under --no-executables: install what an
        #   earlier run left behind, but run nothing to produce more
        def initialize(reporter:, runner:, labels:, dry_run:, executables:)
          @reporter = reporter
          @runner = runner
          @labels = labels
          @dry_run = dry_run
          @executables = executables
        end

        # A clone already in staging is updated in place with `git pull`, and
        # a command that has run is left alone. Everything else that runs, a
        # new clone, a command that has not run yet, and everything under
        # `--refetch`, runs in a scratch directory beside staging and is moved
        # into place only once it succeeds. So a clone or command that fails
        # halfway leaves no partial output that a later run would read as
        # installed, and the previous checkout stays until its replacement
        # exists.
        #
        # @param checkout [Checkout]
        # @param refetch [Boolean] fetch again even when a checkout is there
        # @yield just before a new checkout is moved into place, to record it: a run killed
        #   between the two would otherwise leave a directory nobody knows
        # @return [Boolean] whether this source is ready to install from
        def fetch(checkout, refetch: false)
          return retrieve(checkout) if in_place?(checkout, refetch)

          FileUtils.mkdir_p(checkout.staging)
          Dir.mktmpdir(".fetch-", checkout.staging) do |scratch|
            candidate = checkout.with(staging: scratch)
            next false unless retrieve(candidate)

            yield if block_given?
            publish(candidate.dir, checkout.dir)
            true
          end
        end

        private

        # @param checkout [Checkout]
        # @param refetch [Boolean]
        # @return [Boolean] whether the source can be fetched where it is:
        #   nothing will run (a dry run, a command under --no-executables, a
        #   command that has already run), or it is a clone to pull
        def in_place?(checkout, refetch)
          return true if dry_run || (checkout.source.runs? && !executables)
          return false if refetch || !File.directory?(checkout.dir)

          !checkout.source.runs? || checkout.ran?
        end

        # @param checkout [Checkout]
        # @return [Boolean]
        def retrieve(checkout) = checkout.source.runs? ? run_command(checkout) : current_clone?(checkout)

        # Moves a complete fetch into place. The checkout it replaces is moved
        # aside first and removed only once the new one is there; if the move
        # fails, the old one goes back.
        #
        # @param candidate [String] the finished fetch, in scratch
        # @param dest [String] the source's directory in staging
        # @return [void]
        def publish(candidate, dest)
          aside = BackupName.free(dest) if File.exist?(dest)
          File.rename(dest, aside) if aside
          File.rename(candidate, dest)
          FileUtils.rm_rf(aside) if aside
        rescue SystemCallError
          File.rename(aside, dest) if aside && File.exist?(aside) && !File.exist?(dest)
          raise
        end

        # @return [Reporter]
        attr_reader :reporter

        # @return [Runner]
        attr_reader :runner

        # @return [Labels]
        attr_reader :labels

        # @return [Boolean]
        attr_reader :dry_run

        # @return [Boolean]
        attr_reader :executables

        # @param checkout [Checkout]
        # @return [Boolean] whether the clone is present and current
        def current_clone?(checkout)
          name = checkout.source.name
          if checkout.repo?
            return false unless own_repository?(checkout)

            reporter.note("#{name}: updating #{labels.short(checkout.dir)}")
            return true if dry_run

            git_succeeds?("-C", checkout.dir, "pull", "--ff-only", "--quiet", source: checkout.source, verb: "pull")
          else
            reporter.note("#{name}: cloning #{Agent::Checkout.mask(checkout.source.repo)}")
            return true if dry_run

            FileUtils.mkdir_p(File.dirname(checkout.dir))
            git_succeeds?("clone", "--quiet", "--", checkout.source.repo, checkout.dir, source: checkout.source, verb: "clone")
          end
        end

        # Asked before a pull, a dry run's included: the checkout sits under
        # the home directory, which may be in git itself.
        #
        # @param checkout [Checkout]
        # @return [Boolean] whether git would pull this checkout, and not a repository around it
        def own_repository?(checkout)
          OwnRepository.verify!(checkout.dir, runner:, remedy: "`dota install --refetch` clones it again")
          true
        rescue ConfigError => e
          reporter.bad("#{checkout.source.name}: #{e.message}")
          false
        end

        # Takes argv after `git` as its positional arguments.
        #
        # @param source [Source] named in the failure message, its address masked
        # @param verb [String] "pull" or "clone", for the failure message
        # @return [Boolean]
        def git_succeeds?(*, source:, verb:)
          _out, err, status = runner.capture("git", *)
          return true if status.success?

          said = Agent::Checkout.redact(err.lines.first.to_s.strip, address: source.repo)
          reporter.bad("#{source.name}: git #{verb} failed: #{said}")
          false
        end

        # A command or framework source is fetched by running its command
        # rather than by cloning.
        #
        # It runs once. `npx` re-downloads its package on every invocation and
        # an install is something people run several times a day, so a source
        # whose output is already sitting in staging is left alone.
        # `--refetch` runs it again, into scratch, and replaces the old output
        # only when the new run succeeds.
        #
        # The command runs with its working directory inside staging, which is
        # the whole reason this stays inside the model the rest of the
        # installer is built on. `npx skills add … -g` would write into
        # `~/.claude/skills` instead, where there is no manifest entry to
        # record it, no filter to narrow it and no prune to take it back.
        #
        # @param checkout [Checkout]
        # @return [Boolean] whether the output is there to install from
        def run_command(checkout)
          source = checkout.source
          if checkout.ran?
            reporter.note("#{source.name}: already installed — `--refetch` runs it again")
            return true
          end

          unless executables
            # False, so the source is not counted as reconciled and keeps
            # whatever links it has: not running a command is not an
            # instruction to uninstall.
            reporter.note("#{source.name}: --no-executables, not running: #{source.install}")
            return false
          end

          reporter.note("#{source.name}: $ #{source.install}")
          return true if dry_run

          execute(checkout)
        end

        # A blank `install:` never gets this far: the configuration refuses it.
        #
        # @param checkout [Checkout]
        # @return [Boolean] whether the command exited 0
        def execute(checkout)
          source = checkout.source
          argv = source.argv
          contain(checkout.dir)
          stdout, stderr, status = runner.capture(*argv, chdir: checkout.dir)
          return true if status.success?

          reporter.bad("#{source.name}: #{argv.first} exited #{status.exitstatus}#{said(stderr, stdout)}")
          false
        rescue Errno::ENOENT
          reporter.bad("#{source.name}: #{argv.first} is not on PATH")
          false
        end

        # An installer with a --local flag finds "the current repo" by walking
        # up for a .git, and from inside staging the first one it meets may be
        # whatever repository the work directory sits in. Making the staging
        # directory a repository of its own stops the walk where the
        # containment does.
        #
        # @param dir [String]
        # @return [void]
        def contain(dir)
          FileUtils.mkdir_p(dir)
          runner.capture("git", "init", "-q", dir) unless File.directory?(File.join(dir, ".git"))
        end

        # The last thing a failed command said, whichever stream it said it on.
        # A command that fails is usually explaining itself on one of the two,
        # and reporting only that it exited 1 wastes the explanation.
        #
        # @param streams [Array<String>]
        # @return [String] ready to append to a message, or empty
        def said(*streams)
          line = streams.filter_map { it.to_s.lines.map(&:strip).reject(&:empty?).last }.first
          line ? " — #{line}" : ""
        end
      end
    end
  end
end

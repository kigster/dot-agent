# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    class Sources
      # One install run, start to finish: binaries, then every source, the
      # profile's own first, then the prune and the manifest. Built fresh per run
      # because what it has claimed so far is the run's state and no other's.
      class Installation
        # @param paths [Paths] already resolved through any symlinks
        # @param reporter [Reporter]
        # @param runner [Runner]
        # @param configuration [Configuration] already read and checked
        # @param dry_run [Boolean]
        # @param refetch [Boolean] fetch every source again, replacing each checkout only once its replacement is complete
        # @param executables [Boolean] false runs no installer of any kind
        # @param shortfall [Shortfall] told of everything that fails
        # @param newest [Boolean] move every repository to its newest commit, and record that
        def initialize(paths:, reporter:, runner:, configuration:, dry_run:, refetch:, executables:, shortfall: Shortfall.new, newest: false)
          @newest = newest
          @paths = paths
          @reporter = reporter
          @runner = runner
          @configuration = configuration
          @dry_run = dry_run
          @refetch = refetch
          @executables = executables
          @shortfall = shortfall
          @labels = Labels.new(work: paths.work, home: paths.home)
        end

        # Everything that can refuse runs first, so a refusal leaves the disk
        # as it was: the manifest, the staging and output directories, and
        # every source's paths are checked before any installer runs.
        #
        # @return [Array<String>] the configured sources that were enumerated in full
        # @raise [ConfigError] when a path is unsafe or the manifest cannot be trusted
        def call
          reporter.say(bold("Installing sources into #{paths.work}"))
          reporter.say(reporter.paint("dry run — nothing will be written", 33)) if dry_run
          manifest = Manifest.load(manifest_file)
          preflight!(manifest)
          @commits = Commits.load(paths.profile)
          # From here on, what this run makes is recorded even if the run
          # stops: a clone it made and did not record would read, next time,
          # as somebody else's. Nothing runs after a `kill -9`, so the record is
          # also written before each new checkout and after each source.
          placing = !dry_run
          [paths.staging, paths.skills, paths.plugins].each { Leftovers.settle(it) } if placing
          tools
          reporter.say

          # The manifest is read before anything is placed: only the old
          # record knows which of today's leftovers this installer put there.
          previous = manifest.paths.dup
          linker = Linker.new(manifest:, reporter:, labels:, dry_run:, local: configuration.sources.select(&:local).map(&:name))
          reconciled = place_all(linker)

          pruner = Pruner.new(linker:, reporter:, labels:, plugins: paths.plugins, dry_run:)
          pruner.prune(previous, removed(previous) + reconciled)
          pruner.mention_strays([paths.skills, paths.plugins])
          retire_checkouts(manifest)
          save_commits
          reporter.say
          reporter.say("#{bold(shortfall.empty? ? "Done." : "Done, except for #{shortfall}.")} `list` shows what is installed from where.")
          reconciled
        ensure
          manifest.save if placing
        end

        private

        # @return [Paths]
        attr_reader :paths

        # @return [Reporter]
        attr_reader :reporter

        # @return [Runner]
        attr_reader :runner

        # @return [Configuration]
        attr_reader :configuration

        # @return [Boolean]
        attr_reader :dry_run

        # @return [Boolean]
        attr_reader :refetch

        # @return [Boolean]
        attr_reader :executables

        # @return [Shortfall]
        attr_reader :shortfall

        # @return [Boolean]
        attr_reader :newest

        # @return [Commits]
        attr_reader :commits

        # @return [Labels]
        attr_reader :labels

        # @return [String]
        def manifest_file = File.join(paths.staging, "manifest.json")

        # @param text [String]
        # @return [String]
        def bold(text) = reporter.paint(text, 1)

        # Binaries before skills. A source's `install:` may be one of them, and
        # `bt setup skills` cannot run on a machine that has no `bt`.
        #
        # @return [void]
        def tools
          if executables
            toolbox = Toolbox.new(reporter:, runner:, dry_run:, reinstall: refetch)
            toolbox.install_all(configuration)
            shortfall.installers.concat(toolbox.failures)
          else
            reporter.say
            reporter.note("no installer runs (--no-executables, or refresh): agents: and executables: left alone, command sources not run")
          end
        end

        # @param manifest [Manifest]
        # @return [void]
        # @raise [ConfigError]
        def preflight!(manifest)
          [paths.work, paths.staging, paths.skills, paths.plugins].each { SafePath.reject_link!(it) }
          manifest.contain!(paths.skills, paths.plugins)
          manifest.checkouts.each_key { SafePath.child!(paths.staging, it) }
          configuration.sources.each { preflight_source(checkout_for(it), manifest) }
        end

        # A profile-local or bundled source must be a real tree; a fetched one
        # must resolve inside staging, and a directory already there must be
        # one this installer made.
        #
        # @param checkout [Checkout]
        # @param manifest [Manifest]
        # @return [void]
        # @raise [ConfigError]
        def preflight_source(checkout, manifest)
          return SafePath.tree!(checkout.origin) if checkout.origin

          checkout.content_dir
          SafePath.reject_link!(File.join(checkout.dir, ".git"))
          return unless File.exist?(checkout.dir)
          return if manifest.checkouts.key?(checkout.source.name)

          raise ConfigError, "#{checkout.dir} is already there and dota has no record of making it; move it aside"
        end

        # Owners in the last manifest that the profile no longer lists at all.
        # Removing a source is a decision, unlike a fetch that failed, so what
        # it installed is pruned.
        #
        # @param previous [Hash{String => String}] dest => owner
        # @return [Array<String>]
        def removed(previous) = previous.values.uniq - configuration.sources.map(&:name)

        # The staging directory of a source the profile no longer lists. Only a
        # directory this installer recorded making is removed.
        #
        # @param manifest [Manifest]
        # @return [void]
        def retire_checkouts(manifest)
          (manifest.checkouts.keys - configuration.sources.map(&:name)).each do |name|
            dir = SafePath.child!(paths.staging, name)
            reporter.note("#{name}: no longer in the profile, removing #{labels.short(dir)}") if File.exist?(dir)
            next if dry_run

            FileUtils.rm_rf(dir)
            manifest.checkouts.delete(name)
          end
        end

        # @param source [Source]
        # @return [Checkout] where a source is read from: the profile or the
        #   gem for a local or bundled one, staging for anything fetched
        def checkout_for(source)
          origin = if source.local
                     SafePath.child!(paths.profile, source.local)
                   elsif source.bundled
                     paths.skills_source
                   end
          Checkout.new(source:, staging: paths.staging, origin:)
        end

        # @param linker [Linker]
        # @return [Array<String>] owners enumerated in full, and so safe to prune against
        def place_all(linker)
          FileUtils.mkdir_p([paths.skills, paths.plugins]) unless dry_run
          placement = Placement.new(linker:, reporter:, paths:, labels:, dry_run:)
          fetcher = Fetcher.new(reporter:, runner:, labels:, dry_run:, executables:, commits:, newest:)

          # Profile-local sources go first: the first claim on a name wins, and
          # the profile's own skills and plugins take precedence.
          ordered = configuration.sources.partition(&:local).flatten
          ordered.filter_map do |source|
            reporter.say
            reporter.say(bold(source.name))
            # Whatever prints a ✗ while a source is handled fails that source,
            # so no step has to remember to say so twice. What it installed
            # before stays: a failed source is not among the enumerated.
            before = reporter.failures
            name = reconcile(source, placement, fetcher, linker.manifest)
            failed = reporter.failures > before
            shortfall.sources << source.name if failed
            linker.manifest.save unless dry_run
            name unless failed
          end
        end

        # @param source [Source]
        # @param placement [Placement]
        # @param fetcher [Fetcher]
        # @param manifest [Manifest] where a fetched checkout is recorded
        # @return [String, nil] its name when it was enumerated in full
        def reconcile(source, placement, fetcher, manifest)
          known = configuration.known_agents
          if known.any? && !source.for_any?(known)
            reporter.note(source.targeting_note)
            # Counted as reconciled, so whatever it installed last time is
            # pruned. Being for nobody here is a decision, and skills/
            # converges on what the configuration says. A source that simply
            # could not be fetched keeps its links instead, because a network
            # that was down is not an instruction to uninstall anything.
            return source.name
          end

          checkout = checkout_for(source)
          return placement.place(checkout) if checkout.origin
          return if left_out?(checkout)

          failures = reporter.failures
          return unless fetcher.fetch(checkout, refetch:) { record(source, manifest) }

          placement.place(checkout).tap { |name| record_commit(checkout) if name && source.repo && reporter.failures == failures }
        end

        # Only once its skills are placed: a commit that this machine could not
        # install from is not one to give to the others.
        #
        # @param checkout [Checkout]
        # @return [void]
        def record_commit(checkout)
          commit = Clone.new(checkout, runner:).commit unless dry_run
          commits.record(checkout.source, commit) if commit
        end

        # @return [void]
        def save_commits
          return unless commits.change?(configuration.sources)
          return reporter.note("#{Commits::PATH} would be updated") if dry_run

          commits.save(configuration.sources)
          reporter.note("#{Commits::PATH} is updated; `dota local commit` commits it")
        end

        # A command that has not run yet, under --no-executables. Its name is
        # not among the enumerated, so it keeps whatever links it has: not
        # running a command is not an instruction to uninstall.
        #
        # @param checkout [Checkout]
        # @return [Boolean]
        def left_out?(checkout)
          source = checkout.source
          return false if executables || !source.runs? || checkout.ran?

          reporter.note("#{source.name}: --no-executables, not running: #{source.install}")
          true
        end

        # @param source [Source] about to get a directory in staging
        # @param manifest [Manifest]
        # @return [void]
        def record(source, manifest)
          manifest.checkouts[source.name] = true
          manifest.save
        end
      end
    end
  end
end

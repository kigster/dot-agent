# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    # Pulls external skills and plugins into the work directory, and installs
    # the coding agents and executables a machine should have.
    #
    # The profile's config/configuration.yml decides everything: which
    # agents and executables to install, and which sources to assemble. A
    # source is the gem's own skills (`bundled: true`), a directory checked
    # into the profile (`local: src/...`), a repository cloned into
    # `.sources/<name>`, or a command run there. The work directory holds
    # only what all of that regenerates.
    #
    # A `type: command` source has no repository. It runs its `install:`
    # command inside `.sources/<name>` and then installs what turned up there,
    # which keeps a command installer inside the same manifest, filter and
    # prune that everything else relies on. A `type: framework` source runs the
    # same way but installs more than skills or plugins, wherever it likes, so
    # nothing is adopted from it and nothing is pruned.
    #
    # @example
    #   sources = Dot::Agent::Sources.new(paths: Dot::Agent::Paths.default, reporter: Dot::Agent::Reporter.new)
    #   sources.install(dry_run: true)
    #   puts sources.list
    class Sources
      # The installer's own checks, for a configuration not written yet.
      #
      # @param document [Object] a parsed configuration
      # @return [Configuration]
      # @raise [ConfigError] when the installer would refuse it
      def self.validate(document) = Configuration.new(document)

      # @param value [String] the value of `include_skills:` or one of its kin
      # @return [String, nil] why it is no regular expression; nil when it is one
      def self.filter_fault(value)
        Pattern.compile(value, "", "")
        nil
      rescue ConfigError => e
        e.message.delete_prefix(":  ")
      end

      # @param file [String] a configuration on disk, anywhere
      # @return [Configuration]
      # @raise [ConfigError] when the installer would refuse it
      def self.validate_file(file)
        Configuration.load(file)
      rescue ConfigError => e
        raise ConfigError, "#{file}: #{e.message}"
      end

      # @return [Runner] starts a process as the user, without the variables that tie git to a repository
      def self.runner = Runner.new

      # @param paths [Paths]
      # @param file [String]
      # @return [String] the path as the user knows it, `~/…` under $HOME
      def self.label(paths, file = paths.profile) = Labels.new(work: paths.work, home: paths.home).tilde(file)

      # @param paths [Paths] where everything is read from and written to
      # @param reporter [Reporter] progress lines
      # @param runner [Runner] every process started on the way
      def initialize(paths:, reporter:, runner: Runner.new)
        @paths = paths
        @reporter = reporter
        @runner = runner
        @file = ConfigurationFile.new(paths:, reporter:, runner:)
        @shortfall = Shortfall.new
      end

      # Installs the agents and executables that are missing, then brings
      # every repository to the commit the profile records and links what each
      # source carries. A repository with no commit recorded gets one.
      #
      # @param dry_run [Boolean] say what would happen, write nothing
      # @param refetch [Boolean] fetch every source again into scratch, each replacing its
      #   checkout only once complete, and reinstall tools already present; the recorded commits stay
      # @param executables [Boolean] false runs no installer: no agents, executables or commands
      # @return [Assembly] what the work directory holds now
      # @raise [ConfigError] when there is no valid profile, or the configuration
      #   says something the installer will not guess past
      def install(dry_run: false, refetch: false, executables: true) = assemble(dry_run:, refetch:, executables:)

      # Runs the steps that follow, the copy and the links, and fails at the
      # end when the run could not do all it was asked for. A step that raises
      # does not hide that: the error then names both.
      #
      # @param run [String] "install" or "refresh", for the message
      # @yield the steps that follow; none when no block is given
      # @return [void]
      # @raise [Incomplete] when an installer or a source failed
      # @raise [Error] what a step raised, when nothing else had failed
      def complete!(run)
        yield if block_given?
        raise Incomplete, incomplete(run) unless shortfall.empty?
      rescue Incomplete
        raise
      rescue Error => e
        raise if shortfall.empty?

        raise Incomplete, "#{incomplete(run)}\n#{e.message}"
      end

      # What the last run still counts as installed and could not put in the
      # work directory: its source failed while the copy was missing. The copy
      # in ~/.agents is then the only one, and stays.
      #
      # @return [Array<String>] such as "plugins/tidy"
      def held
        missing = manifest.paths.keys.reject { File.exist?(it) || File.symlink?(it) }
        missing.map { File.join(File.basename(File.dirname(it)), File.basename(it)) }
      end

      # Moves every repository to its newest commit, records that and relinks,
      # running no agent, executable or command installer.
      #
      # @param dry_run [Boolean]
      # @return [Assembly] as {#install}
      # @raise [ConfigError]
      def refresh(dry_run: false) = assemble(dry_run:, executables: false, newest: true)

      # A profile with no configuration yet has no sources, and that is an answer:
      # the skills about dota may be installed all the same.
      #
      # @return [String] what is configured and what is installed
      # @raise [ConfigError] when there is no profile, its configuration is invalid,
      #   or the install record is not one dota wrote
      def list
        work = resolved
        file.profile!
        Listing.new(reporter:, runner:, staging: work.staging, divergent: Divergent.new(paths: work, manifest:))
               .render(file.unwritten? ? nil : file.load.sources, manifest, commits: Commits.load(work.profile), config_label: file.label,
                                                                            own: own_skills)
      end

      # Everything `install` would refuse about the profile, refused without
      # touching the disk.
      #
      # @return [Configuration] the configuration, read and found valid
      # @raise [ConfigError] when there is no configuration, or it is invalid
      def check
        file.load.tap { reporter.ok("#{file.label} is valid") }
      end

      # @return [Assembly] what an earlier run left in the work directory
      # @raise [ConfigError] when there is no configuration, or it is invalid
      def assembled = assembly(file.load)

      # What a skill or plugin of the profile's own would take precedence over:
      # what the last install put there, or a skill of the gem's.
      #
      # @param kind [Symbol] :skills or :plugins
      # @param name [String]
      # @return [String, nil] the name of the source that has one of that name, as far as this machine knows
      # @raise [ConfigError] when there is no valid configuration, or the record of the last install is damaged
      def provider(kind, name)
        work = resolved
        installed = manifest.owner(File.join(work.public_send(kind), name))
        return installed if installed || kind != :skills || !File.directory?(File.join(work.skills_source, name))

        file.load.sources.find { it.bundled && it.wants?("skills", name) }&.name
      end

      # The `agents` and `executables` verbs: the same reconciliation a bare
      # install does, narrowed to the names asked for, and reporting only
      # unless the verb says otherwise.
      #
      # @param kind [String] "agents" or "executables"
      # @param verb [String, nil] nil reports, "install" installs what is missing, "update" runs `update:` lines
      # @param names [Array<String>] narrow the block to these; empty means all of it
      # @param dry_run [Boolean]
      # @param reinstall [Boolean] run the installer even for one already here
      # @param executables [Boolean] false refuses any verb, since every verb runs an installer
      # @return [void]
      # @raise [UsageError] for a kind or verb nothing implements
      # @raise [ConfigError] for a name the block does not list, a named entry with no line for
      #   the verb to run, a verb --no-executables forbids, or no configuration at all
      # @raise [InstallerFailed] when any selected installer or update exited nonzero
      def tools(kind, verb = nil, names = [], dry_run: false, reinstall: false, executables: true)
        raise UsageError, "unknown block #{kind.inspect}, expected #{Vocabulary::TOOL_KINDS.join(" or ")}" unless Vocabulary::TOOL_KINDS.include?(kind)
        raise UsageError, "unknown verb #{verb.inspect}, expected #{Vocabulary::TOOL_VERBS.join(" or ")}" unless verb.nil? || Vocabulary::TOOL_VERBS.include?(verb)
        # Refused before the block is even read, so whether it is empty cannot
        # change the answer.
        raise ConfigError, "#{file.label}: `#{kind} #{verb}` runs installers, which --no-executables forbids" if verb && !executables

        configuration = file.load
        return nothing_listed(kind, configuration) if configuration.tools(kind).empty?

        selected = narrow(kind, configuration.tools(kind), names)
        toolbox = Toolbox.new(reporter:, runner:, dry_run:, reinstall:)
        toolbox.runnable!(kind, selected, verb) if verb && names.any?
        verb == "update" ? toolbox.update(kind, selected) : toolbox.reconcile(kind, selected, installing: verb == "install")
        raise InstallerFailed, "#{kind}: #{toolbox.failures.join(", ")} failed" if toolbox.failures.any?
      end

      # @return [Boolean] whether the profile's configuration has uncommitted edits
      def modified? = file.modified?

      # @return [String] the profile's configuration file, `~/…` when under $HOME
      def config_label = file.label

      # @return [void]
      # @raise [ConfigError] when there is no valid profile
      def ready! = file.ready!

      # @return [void]
      # @raise [ConfigError] when there is no profile; one without a configuration passes
      def profile! = file.profile!

      # @param dry_run [Boolean]
      # @return [void]
      def sync_schema(dry_run:) = file.sync_schema(dry_run:)

      private

      # @return [Array<String>] the skills about dota that the gem installed: one
      #   that a source brought under the same name is that source's
      def own_skills = OwnSkills.installed(paths) - Assembly.owners_in(manifest).keys.map { it.delete_prefix("skills/") }

      # @param run [String]
      # @return [String]
      def incomplete(run) = "the #{run} is incomplete: #{shortfall}. See the ✗ lines above, then run it again"

      # @param options [Hash] of {Installation}
      # @return [Assembly]
      def assemble(refetch: false, **)
        configuration = file.load
        previous = Assembly.owners_in(manifest)
        reconciled = Installation.new(paths: resolved, reporter:, runner:, configuration:, refetch:, shortfall:, **).call
        assembly(configuration, previous:, reconciled:)
      end

      # @return [Paths]
      attr_reader :paths

      # @return [Reporter]
      attr_reader :reporter

      # @return [Runner]
      attr_reader :runner

      # @return [ConfigurationFile]
      attr_reader :file

      # @return [Shortfall] what this object's runs could not do
      attr_reader :shortfall

      # @param configuration [Configuration]
      # @param previous [Hash{String => String}] what the work directory held before, by source
      # @param reconciled [Array<String>] the sources this run enumerated in full
      # @return [Assembly]
      def assembly(configuration, previous: {}, reconciled: [])
        Assembly.new(owners: Assembly.owners_in(manifest), previous:, sources: configuration.sources, reconciled:)
      end

      # @return [Manifest] the work directory's record, as it is on disk now
      def manifest = Manifest.load(File.join(resolved.staging, "manifest.json"))

      # The manifest records absolute paths, and the work directory is often
      # reachable by more than one of them (a symlinked home, macOS's /var).
      # Two runs that disagreed about the spelling would each read the other's
      # links as stale, so every run spells it the way the filesystem does,
      # the first one included, which creates it.
      #
      # @return [Paths]
      def resolved = paths.with(**%i[work resources profile].to_h { [it, SafePath.real(paths.public_send(it))] })

      # What to do about an empty block. Minimal lists no agents and does not ask;
      # Claude Code, Codex and Gemini Neon name their own. Only a manual
      # selection asks about the executables one by one.
      #
      # @return [Hash{String => Array(String, String)}] kind => what it lists, and the command that asks about them
      ASKING = {
        "agents" => ["coding agents",
                     "`dota configure` asks which ones you use, unless you start from Minimal, Claude Code, Codex or Gemini Neon"],
        "executables" => ["executables", "`dota configure --flow manual` asks about each one in the complete configuration"]
      }.freeze
      private_constant :ASKING

      # Says that there is nothing to report, install or update, and what to do.
      #
      # @param kind [String]
      # @param configuration [Configuration]
      # @return [void]
      def nothing_listed(kind, configuration)
        what, command = ASKING.fetch(kind)
        reporter.say
        reporter.note(configuration.block?(kind) ? "no #{what} are listed yet in #{file.label}" : "#{file.label} has no #{kind}: block")
        reporter.note("#{command}; `dota configure --edit` opens the file")
      end

      # @param kind [String]
      # @param tools [Array<Tool>]
      # @param names [Array<String>]
      # @return [Array<Tool>]
      # @raise [ConfigError] for a name the block does not list
      def narrow(kind, tools, names)
        return tools if names.empty?

        unknown = names - tools.map(&:name)
        raise ConfigError, "#{file.label}: not listed under #{kind}: #{unknown.join(", ")}" unless unknown.empty?

        tools.select { names.include?(it.name) }
      end
    end
  end
end

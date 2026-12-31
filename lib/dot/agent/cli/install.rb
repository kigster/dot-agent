# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      # Builds this machine's agentic environment from the personal profile in
      # three steps: assemble skills and plugins from its configuration, copy
      # them into ~/.agents with every link resolved, then link ~/.agents into
      # ~/.claude and every agent's instructions file to ~/.agents/AGENTS.md.
      #
      # The profile is checked first, whatever the selection, so a missing or
      # invalid profile is refused before anything is installed or written.
      #
      # `--[no-]skills`, `--[no-]plugins` and `--[no-]agents-md` narrow the run
      # through a {Selection}, and each step runs only when the selection needs
      # it: `--agents-md` alone fetches no source and runs no installer. The
      # skills about dota itself go in with every selection, see {OwnSkills}.
      #
      # Afterwards a {ProfileSync} offers to commit and push what the profile
      # holds that its remote does not.
      class Install < Command
        desc "Install everything the profile lists into ~/.agents, then link it into ~/.claude"

        option :dry_run, type: :boolean, default: false, aliases: ["-n"], desc: "Say what would happen, change nothing"
        option :overwrite, type: :boolean, default: false,
                           desc: "Also replace what is already in ~/.agents, saving edits under ~/.agents/.backups first (AGENTS.md beside itself, as " \
                                 "AGENTS.md.backup.on.<date>); repoint links that aim elsewhere"
        option :refetch, type: :boolean, default: false,
                         desc: "Fetch every source again, each checkout replaced only once its new one is complete, and run the " \
                               "installers of agents and executables already present"
        option :sources, type: :boolean, default: true, desc: "Assemble skills and plugins first (--no-sources copies what is there)"
        option :setup, type: :boolean, default: true, desc: "Link ~/.agents into ~/.claude afterwards"
        option :executables, type: :boolean, default: true,
                             desc: "Run agent, executable and command installers (claude, npx, curl)"
        # No default on the three selectors: absent (nil) means "no say", which
        # is not the same as --no-x (false).
        option :skills, type: :boolean,
                        desc: "Install skills; alone or with --plugins/--agents-md, only those. --no-skills: all but skills"
        option :plugins, type: :boolean,
                         desc: "Install plugins; alone or with --skills/--agents-md, only those. --no-plugins: all but plugins"
        option :agents_md, type: :boolean,
                           desc: "Install ~/.agents/AGENTS.md and link every agent to it; alone, nothing else. " \
                                 "--no-agents-md: all but that"
        option :yes, type: :boolean, default: false, aliases: ["-y"],
                     desc: "Afterwards, commit and push the profile's changes without asking"

        example ["", "--dry-run", "--agents-md", "--skills --plugins", "--no-skills", "--skills --no-executables",
                 "--overwrite"]

        # @param options [Hash{Symbol => Boolean, nil}] the flags above
        # @return [void]
        # @raise [Selection::Conflict] when --x and --no-y are mixed
        # @raise [Sources::Incomplete] at the end, when an installer or a source failed
        def call(**options)
          selection = Selection.from_flags(options)
          dry_run = options[:dry_run]
          paths = paths(profile: options[:profile])
          sources = Sources.new(paths:, reporter:)
          sources.ready!
          # Read first: a manifest in conflict is refused before anything is fetched.
          manifest = FileManifest.load(paths)
          ui.warn("#{sources.config_label} has uncommitted changes; installing the working copy") if sources.modified?

          assembly = if assemble?(options, selection)
                       reporter.say(reporter.paint("Assembling skills and plugins", 1))
                       sources.install(dry_run:, refetch: options[:refetch], executables: options[:executables])
                     else
                       sources.check
                       sources.assembled
                     end
          # Only once the configuration passed: a refused run writes nothing.
          sources.sync_schema(dry_run:)

          sources.complete!("install") do
            listing = manifest.listing(assembly:, reporter:, dry_run:)
            set_up(paths:, dry_run:, selection:, held: sources.held, listing:, owners: assembly.owners, **options.slice(:overwrite, :setup, :yes))
          end
        end

        private

        # Everything after the assembly: the copy, the links, and the offer to
        # commit and push the profile.
        #
        # @param paths [Paths]
        # @param dry_run [Boolean]
        # @param selection [Selection]
        # @param held [Array<String>] see {Sources#held}
        # @param listing [FileManifest::Listing]
        # @param owners [Hash{String => String}] see {Sources::Assembly}
        # @param overwrite [Boolean]
        # @param setup [Boolean] whether to link ~/.agents into every agent
        # @param yes [Boolean] commit and push without asking
        # @return [void]
        # @raise [Error] at the end, when an agent's folder could not be written
        def set_up(paths:, dry_run:, selection:, held:, listing:, owners:, overwrite: false, setup: true, yes: false)
          Copier.new(paths:, reporter:, dry_run:, overwrite:, selection:, held:, following: listing.following, listing:).call
          own_skills = OwnSkills.new(paths:, reporter:, dry_run:, overwrite:, owners:)
          own_skills.copy
          if setup
            link(paths:, dry_run:, overwrite:, selection:)
            own_skills.link
          end
          Copier::PathHint.new(paths:, reporter:).call if selection.include?(Selection::CORE)
          ProfileSync.new(paths:, reporter:, prompt:).call(yes:, dry_run:)
          own_skills.finish!
        end

        # @param paths [Paths]
        # @param dry_run [Boolean]
        # @param overwrite [Boolean] repoint links that aim somewhere else
        # @param selection [Selection]
        # @return [void]
        def link(paths:, dry_run:, overwrite:, selection:)
          Linker.new(paths:, reporter:, dry_run:, overwrite:, selection:).call
        end

        # @param options [Hash{Symbol => Boolean, nil}]
        # @param selection [Selection]
        # @return [Boolean] whether to fetch sources: only skills, plugins and
        #   the executables come from there, so AGENTS.md alone does not
        def assemble?(options, selection) = options[:sources] && selection.environment?
      end
    end
  end
end

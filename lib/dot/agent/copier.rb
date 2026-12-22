# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    # Copies the gem's resources and the assembled skills and plugins into
    # ~/.agents, with every symlink resolved, so ~/.agents holds real files and
    # the gem or the work dir can be moved or deleted without anything dangling.
    #
    # This is the middle of three steps: the sources build makes skills/ and
    # plugins/ in the work dir before it, and the linking step points ~/.claude
    # at ~/.agents after it. The trade it makes on purpose: editing a skill no
    # longer shows up in ~/.claude until this runs again, because an installed
    # tree that keeps working when its source moves is worth a copy step.
    #
    # A folder already in ~/.agents is compared item by item. An item not there
    # yet is copied in. A skill or plugin from a fetched source that is there is
    # left as it is, unless the run updates (`refresh`) or overwrites: then one
    # dot-agent copied and nobody edited follows its source, as context, scripts
    # and the skills the profile holds itself always do. An edited or hand-made one needs --overwrite, which saves it
    # under ~/.agents/.backups first (AGENTS.md is saved beside itself, as
    # AGENTS.md.backup.on.<date>).
    #
    # @example
    #   Dot::Agent::Copier.new(paths: Dot::Agent::Paths.default, reporter: Dot::Agent::Reporter.new).call
    class Copier
      # @return [String] the instructions' name in ~/.agents, its only file outside a folder
      INSTRUCTIONS = "AGENTS.md"

      # @param paths [Paths]
      # @return [Array<String>] the folders and files the copy puts in ~/.agents
      def self.labels(paths) = Table.for(paths).map(&:label)

      # The copy every step uses: links resolved, `.git` left out, and nothing
      # at the destination until it is complete.
      #
      # @param from [String] a file, a directory, or a link to either
      # @param to [String] replaced with what from holds
      # @return [void]
      # @raise [Error] when something cannot be read
      def self.copy(from, to) = Tree.copy(from, to)

      # Moves an item out of the way, under ~/.agents/.backups rather than
      # beside it, where a dated copy of a skill would be linked into ~/.claude
      # as one more skill.
      #
      # @param agents [String] the ~/.agents directory
      # @param label [String] the item's folder there
      # @param path [String] the item
      # @param dry_run [Boolean] only say where it would go
      # @return [String] where it went, relative to ~/.agents
      def self.set_aside(agents, label, path, dry_run: false)
        folder = File.join(agents, ".backups", label)
        saved = BackupName.free(File.join(folder, File.basename(path)))
        unless dry_run
          FileUtils.mkdir_p(folder)
          FileUtils.mv(path, saved)
        end
        saved.delete_prefix("#{agents}/")
      end

      # @param paths [Paths]
      # @return [InstallRecord] what is installed, with the copies a killed run had finished and not recorded
      # @raise [ConfigError] when the record is not one dota wrote
      def self.installed(paths) = Provenance.load(paths).store

      # Forgets what a killed run was copying, once that is removed.
      #
      # @param paths [Paths]
      # @return [void]
      def self.forget_unfinished(paths) = Pending.new(Pending.path(paths)).clear

      # @param paths [Paths]
      # @param reporter [Reporter]
      # @param dry_run [Boolean] say what would be copied, write nothing
      # @param overwrite [Boolean] replace what is already installed
      # @param update [Boolean] bring installed skills and plugins up to date, as `refresh` does; `install`
      #   leaves one that is there as it is
      # @param following [Array<String>] the skills and plugins brought up to date all the same, as
      #   `skills/tidy`: those whose source is the profile
      # @param selection [Selection] which rows of the copy table this run covers
      # @param held [Array<String>] items, such as "plugins/tidy", that stay though the work directory lacks them; see {Sources#held}
      # @param listing [FileManifest::Listing, nil] told what was copied; nil keeps no manifest
      def initialize(paths:, reporter:, dry_run: false, overwrite: false, update: false, following: [], selection: Selection.everything,
                     held: [], listing: nil)
        @paths = paths
        @reporter = reporter
        @dry_run = dry_run
        @overwrite = overwrite
        @update = update
        @following = following
        @listing = listing
        @selection = selection
        @held = held
        @preflight = Preflight.new(paths:, reporter:, dry_run:, overwrite:, selection:)
      end

      # @return [Summary] what was copied, left alone, skipped and refused
      # @raise [NotBuilt] when the sources build produced no skills
      # @raise [LinkedHome] when ~/.agents is a symlink and overwrite is off
      # @raise [ConfigError] when the install record is not one dota wrote
      # @raise [Error] when a file cannot be copied
      def call
        preflight.require_built!
        header
        preflight.release_link!
        [paths.skills, paths.plugins].each { Leftovers.settle(it) } unless dry_run
        FileUtils.mkdir_p(paths.agents) unless dry_run
        [paths.agents, *self.class.labels(paths).map { File.join(paths.agents, it) }].each { Leftovers.settle(it) } unless dry_run
        provenance = Provenance.load(paths)
        placer = Placer.new(agents: paths.agents, reporter:, dry_run:, overwrite:, update:, following:, provenance:, held:)
        entries = Table.for(paths).select { selection.include?(it.part) }
        # Saved after every row, so a run killed outright forgets one row at most.
        summary = entries.sum(Summary.zero) do |entry|
          placer.call(entry).tap { provenance.save unless dry_run }
        end
        listing&.update(entries, placer.outcomes)
        footer(summary)
        summary
      ensure
        # What was copied before an error is recorded all the same.
        provenance.save if provenance && !dry_run
      end

      private

      # @return [Paths]
      attr_reader :paths

      # @return [Reporter]
      attr_reader :reporter

      # @return [Boolean]
      attr_reader :dry_run

      # @return [Boolean]
      attr_reader :overwrite

      # @return [Boolean]
      attr_reader :update

      # @return [Array<String>]
      attr_reader :following

      # @return [FileManifest::Listing, nil]
      attr_reader :listing

      # @return [Selection]
      attr_reader :selection

      # @return [Array<String>]
      attr_reader :held

      # @return [Preflight] the checks that can stop the run before it copies
      attr_reader :preflight

      # @return [void]
      def header
        reporter.say
        reporter.say(reporter.paint("Copying #{paths.resources} and #{paths.work} into #{paths.agents}", 1))
        reporter.say(reporter.paint("selection: #{selection}", 2)) unless selection.everything?
        reporter.say(reporter.paint("dry run: nothing will be written", 33)) if dry_run
        reporter.say
      end

      # @param summary [Summary]
      # @return [void]
      def footer(summary)
        reporter.say
        reporter.say("  #{reporter.paint(summary.to_s, 1)}")
        return unless summary.kept_anything? && !overwrite

        reporter.say
        reporter.say("  #{reporter.paint("Edited or hand-made items were left alone. Re-run with --overwrite to replace them; " \
                                         "the old ones go to ~/.agents/.backups, AGENTS.md beside itself as AGENTS.md.backup.on.<date>.", 33)}")
      end
    end
  end
end

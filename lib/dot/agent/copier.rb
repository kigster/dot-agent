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
    # A folder already in ~/.agents is compared item by item: an item not there
    # yet is copied in, one dot-agent copied and nobody edited follows its
    # source, and anything else is left alone and reported. So a new or
    # updated skill arrives without --overwrite, and an edited one still needs
    # it, which saves the edit under ~/.agents/.backups first (AGENTS.md is
    # saved beside itself, as AGENTS.md.backup.on.<date>).
    #
    # @example
    #   Dot::Agent::Copier.new(paths: Dot::Agent::Paths.default, reporter: Dot::Agent::Reporter.new).call
    class Copier
      # @param paths [Paths]
      # @param reporter [Reporter]
      # @param dry_run [Boolean] say what would be copied, write nothing
      # @param overwrite [Boolean] replace what is already installed
      # @param selection [Selection] which rows of the copy table this run covers
      def initialize(paths:, reporter:, dry_run: false, overwrite: false, selection: Selection.everything)
        @paths = paths
        @reporter = reporter
        @dry_run = dry_run
        @overwrite = overwrite
        @selection = selection
        @preflight = Preflight.new(paths:, reporter:, dry_run:, overwrite:, selection:)
      end

      # @return [Summary] what was copied, left alone, skipped and refused
      # @raise [NotBuilt] when the sources build produced no skills
      # @raise [LinkedHome] when ~/.agents is a symlink and overwrite is off
      # @raise [Error] when a file cannot be copied
      def call
        preflight.require_built!
        header
        preflight.release_link!
        table = Table.for(paths)
        provenance = Provenance.load(paths.agents, labels: table.map(&:label))
        FileUtils.mkdir_p(paths.agents) unless dry_run
        placer = Placer.new(agents: paths.agents, reporter:, dry_run:, overwrite:, provenance:)
        summary = table.select { selection.include?(it.part) }.sum(Summary.zero) { placer.call(it) }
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

      # @return [Selection]
      attr_reader :selection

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

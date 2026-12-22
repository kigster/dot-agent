# frozen_string_literal: true

module Dot
  module Agent
    # The file manifest, `config/file-manifest.csv` in the profile: every file
    # `dota` installs, with its SHA-256 and the source it came from. It is
    # committed with the profile and shared by every machine, so it says what
    # the profile installs, not what this machine has: that is the
    # {InstallRecord}.
    #
    # It decides nothing. The configuration says what is installed; a skill
    # missing here is installed all the same, with a warning, and listed.
    #
    # @example
    #   manifest = Dot::Agent::FileManifest.load(paths)
    #   listing = manifest.listing(assembly: sources.install, reporter:, dry_run: false)
    #   Dot::Agent::Copier.new(paths:, reporter:, listing:).call
    class FileManifest
      # @param paths [Paths]
      # @return [FileManifest] what the profile has, or an empty one
      # @raise [ConfigError] when the file is a link, is in conflict, or is not one dota wrote
      def self.load(paths)
        return new(paths:, rows: [], fresh: true) unless File.directory?(paths.profile)

        file = SafePath.child!(File.realpath(paths.profile), PATH)
        new(paths:, rows: Table.read(file, labels: Copier.labels(paths)), fresh: !File.exist?(file))
      end

      # @return [String] where it is in the profile
      PATH = "config/file-manifest.csv"

      # @param paths [Paths]
      # @param rows [Array<Row>]
      # @param fresh [Boolean] whether there is no file yet
      def initialize(paths:, rows:, fresh:)
        @paths = paths
        @rows = rows
        @fresh = fresh
      end

      # @return [Array<Row>] sorted by path; more than one for a path that two machines changed
      attr_reader :rows

      # @return [Boolean] whether the profile has no manifest yet
      def fresh? = fresh

      # @param assembly [Sources::Assembly] which source each skill and plugin came from
      # @param reporter [Reporter]
      # @param dry_run [Boolean]
      # @return [Listing] what brings the manifest up to date after a copy
      def listing(assembly:, reporter:, dry_run:) = Listing.new(manifest: self, paths:, assembly:, reporter:, dry_run:)

      private

      # @return [Paths]
      attr_reader :paths

      # @return [Boolean]
      attr_reader :fresh
    end
  end
end

# frozen_string_literal: true

require "stringio"

module Dot
  module Agent
    # Names what looks like a secret in what is about to be committed to the
    # profile, or pushed from it: the file, the line and the kind, never the
    # value. Whoever asks decides what follows; `install` and `gather` then
    # offer no commit, and `dota local commit` and `push` go on.
    #
    # @example
    #   Dot::Agent::Suspects.new(paths:, reporter:).in_changes?(git) #=> true, after a warning for each
    class Suspects
      # @return [Integer] how many are named; the rest are counted
      SHOWN = 20

      # @param paths [Paths]
      # @param reporter [Reporter]
      def initialize(paths:, reporter:)
        @paths = paths
        @reporter = reporter
        @secrets = Secrets.new(rules_file: paths.secret_rules)
      end

      # @param files [Array<String>] absolute
      # @return [Boolean] whether there is any
      def in_files?(files)
        named?(files.flat_map { |file| secrets.scan(file).map { [place(file, it), it.what] } })
      end

      # @param git [ProfileGit]
      # @param only [Array<String>] as {ProfileGit#changes} takes them
      # @return [Boolean] whether a commit would hold any
      # @raise [ConfigError] when git cannot tell
      def in_changes?(git, *only) = in_files?(git.changed_files(*only).map { File.join(paths.profile, it) })

      # Looks at every version of every file, since a secret that a later
      # commit took out again is pushed all the same.
      #
      # @param git [ProfileGit]
      # @return [Boolean] whether a commit origin does not have holds any
      # @raise [ConfigError] when git cannot tell
      def in_unpushed?(git)
        versions = git.unpushed_files
        found = {}
        git.each_content(versions) { |version, bytes| found[version] = in_version(version, bytes) }
        named?(versions.flat_map { found.fetch(it) })
      end

      private

      # @return [Paths]
      attr_reader :paths

      # @return [Reporter]
      attr_reader :reporter

      # @return [Secrets]
      attr_reader :secrets

      # @param version [ProfileGit::Version]
      # @param bytes [String] what it holds
      # @return [Array<Array(String, String)>] where, and what
      def in_version(version, bytes)
        file = File.join(paths.profile, version.path)
        secrets.scan(file, StringIO.new(bytes)).map { ["#{place(file, it)}, in commit #{version.commit},", it.what] }
      end

      # @param file [String]
      # @param finding [Secrets::Finding]
      # @return [String] the file, from the profile's folder when it is in there, and the line
      def place(file, finding)
        inside = file.start_with?("#{paths.profile}/")
        shown = inside ? Sources::Labels.printable(file.delete_prefix("#{paths.profile}/")) : Sources.label(paths, file)
        finding.line ? "#{shown}:#{finding.line}" : shown
      end

      # @param found [Array<Array(String, String)>] where, and what
      # @return [Boolean]
      def named?(found)
        found = found.uniq
        found.first(SHOWN).each { |where, what| reporter.warn("#{where} looks like it holds #{what}") }
        reporter.warn("... and #{found.size - SHOWN} more") if found.size > SHOWN
        found.any?
      end
    end
  end
end

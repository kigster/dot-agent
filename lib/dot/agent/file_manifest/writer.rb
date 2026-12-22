# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    class FileManifest
      # Writes the CSV into a profile, and with the first one
      # the `.gitattributes` rule that lets git merge two machines' versions.
      class Writer
        # @return [String] the rule, which the profile template has too
        RULE = "#{PATH} merge=union".freeze

        # @param profile [String] the profile directory
        def initialize(profile)
          @profile = File.realpath(profile)
        end

        # @param rows [Array<Row>] one per path, or two where git merged two versions
        # @return [Boolean] whether the file says something else, or is not there
        def change?(rows) = !File.exist?(file) || File.binread(file) != text(rows).b

        # @param rows [Array<Row>] one per path, or two where git merged two versions
        # @return [void]
        def call(rows)
          FileUtils.mkdir_p(File.dirname(file))
          add_rule unless File.exist?(file)
          SafePath.write_atomically(file, text(rows))
        end

        private

        # @return [String]
        attr_reader :profile

        # @return [String]
        # @raise [ConfigError] when it is a link
        def file = SafePath.child!(profile, PATH)

        # @param rows [Array<Row>]
        # @return [String]
        def text(rows) = Table.generate(rows.sort_by(&:to_a))

        # A rule somebody wrote for the manifest is theirs, whatever it says.
        #
        # @return [void]
        def add_rule
          attributes = SafePath.child!(profile, ".gitattributes")
          rules = File.exist?(attributes) ? File.read(attributes) : ""
          return if rules.lines.any? { it.split.first == PATH }

          rules += "\n" unless rules.empty? || rules.end_with?("\n")
          SafePath.write_atomically(attributes, "#{rules}#{RULE}\n")
        end
      end
    end
  end
end

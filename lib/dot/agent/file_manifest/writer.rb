# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    class FileManifest
      # Writes the CSV into a profile, one row per file, and with the first one
      # the `.gitattributes` rule that lets git merge two machines' versions.
      class Writer
        # @return [String] the rule, which the profile template has too
        RULE = "#{PATH} merge=union".freeze

        # @param profile [String] the profile directory
        def initialize(profile)
          @profile = File.realpath(profile)
        end

        # @param rows [Array<Row>] one per path
        # @return [Boolean] whether the file changed
        def call?(rows)
          file = SafePath.child!(profile, PATH)
          text = Table.generate(rows.sort_by(&:path))
          first = !File.exist?(file)
          return false if !first && File.binread(file) == text.b

          FileUtils.mkdir_p(File.dirname(file))
          add_rule if first
          SafePath.write_atomically(file, text)
          true
        end

        private

        # @return [String]
        attr_reader :profile

        # A rule somebody wrote for the manifest is theirs, whatever it says.
        #
        # @return [void]
        def add_rule
          file = SafePath.child!(profile, ".gitattributes")
          text = File.exist?(file) ? File.read(file) : ""
          return if text.lines.any? { it.split.first == PATH }

          text += "\n" unless text.empty? || text.end_with?("\n")
          SafePath.write_atomically(file, "#{text}#{RULE}\n")
        end
      end
    end
  end
end

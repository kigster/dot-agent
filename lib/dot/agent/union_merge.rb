# frozen_string_literal: true

module Dot
  module Agent
    # The profile's `.gitattributes` rule that lets git merge two machines'
    # versions of a file dota keeps there: `union` keeps the lines of both.
    module UnionMerge
      module_function

      # Adds the rule, unless there is one for the file: that one is
      # somebody's, whatever it says.
      #
      # @param profile [String] the profile directory, without links
      # @param path [String] of the file, relative to it
      # @return [void]
      # @raise [ConfigError] when `.gitattributes` is a link
      def add(profile, path)
        attributes = SafePath.child!(profile, ".gitattributes")
        rules = File.exist?(attributes) ? File.read(attributes) : ""
        return if rules.lines.any? { it.split.first == path }

        rules += "\n" unless rules.empty? || rules.end_with?("\n")
        SafePath.write_atomically(attributes, "#{rules}#{path} merge=union\n")
      end
    end
  end
end

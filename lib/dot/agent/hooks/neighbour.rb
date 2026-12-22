# frozen_string_literal: true

module Dot
  module Agent
    class Hooks
      # Claude Code's settings as Grok finds them: Grok runs the hooks in
      # ~/.claude/settings.json by itself, so dota gives it only the others.
      # The file decides, not the record: a hook its user deleted there is
      # one Grok does not have.
      class Neighbour
        # @param target [Target] Claude Code's
        # @param claim [Claim, nil] what the record says dota added to its file
        # @param home [String] the home directory
        def initialize(target:, claim:, home:)
          @target = target
          @claim = claim
          @home = home
        end

        # @param entries [Array<Entry>]
        # @param settled [Boolean] whether this run brings the file up to date
        # @return [Array(Array<Entry>, Array<Entry>)] the ones Grok reads there, and the ones it does not
        def split(entries, settled:)
          return [[], entries] unless target.path == File.join(home, ".claude", "settings.json")

          theirs = entries.to_h { [it, target.dialect.translate([it]).first.first] }
          there = settled ? theirs.values.compact : present(theirs.values.compact)
          entries.partition { there.include?(theirs[it]) }
        end

        private

        # @return [Target]
        attr_reader :target

        # @return [Claim, nil]
        attr_reader :claim

        # @return [String]
        attr_reader :home

        # @param desired [Array<Entry>]
        # @return [Array<Entry>] the ones in the file, as they are or as their user edited them
        def present(desired)
          document = Document.parse(File.read(target.path), target.path)
          edits = Edits.new(document, owned: claim ? claim.entries : [], desired:)
          desired.select { document.include?(it) || edits.standing_for(it) }
        rescue SystemCallError, ConfigError
          # Nobody knows what Grok makes of it. Twice is better than never, and Grok runs identical hooks once.
          []
        end
      end
    end
  end
end

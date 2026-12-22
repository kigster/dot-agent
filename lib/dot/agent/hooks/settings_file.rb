# frozen_string_literal: true

require "fileutils"
require "json"

module Dot
  module Agent
    class Hooks
      # A JSON file the agent, its user and other tools write as well, such as
      # ~/.claude/settings.json. Single handlers are merged in and taken out.
      class SettingsFile < Destination
        # @param desired [Array<Entry>, nil] the hooks the file should have from dota; nil or empty for none
        # @return [Change]
        # @raise [ConfigError] when the file cannot be merged into
        def plan(desired)
          before = content
          document = Document.parse(before, label)
          lines = []
          edits = Edits.new(document, owned:, desired: desired.to_a)
          retire(owned - desired.to_a, document, edits, lines)
          claimed = settle(desired.to_a, document, edits, lines)
          created = claim ? claim.created : before.nil?
          Change.new(path:, lines:, during: claiming(owned | claimed, created), after: claiming(claimed, created),
                     write: writer(before, document, created))
        end

        # @return [Array<String>] a line for each hook of dota's that is still as dota added it
        def installed
          document = Document.parse(content, label)
          owned.select { document.include?(it) }.map { "#{label}: #{it.label}" }
        end

        # @return [Array<String>] a line for each hook of dota's that somebody changed
        def edited
          edits = Edits.new(Document.parse(content, label), owned:, desired: [])
          owned.select { edits.abandoned?(it) }.map { "#{label}: #{it.label}" }
        end

        private

        # @return [Array<Entry>] what the record says is dota's
        def owned = claim ? claim.entries : []

        # @param entries [Array<Entry>]
        # @param created [Boolean]
        # @return [Claim, nil]
        def claiming(entries, created) = (Claim.new(agent:, created:, entries:) if entries.any?)

        # @param entries [Array<Entry>] dota's, and no longer wanted
        # @param document [Document]
        # @param edits [Edits]
        # @param lines [Array]
        # @return [void]
        def retire(entries, document, edits, lines)
          entries.each do |entry|
            if document.include?(entry)
              document.remove(entry)
              lines << [:ok, "#{agent}: #{entry.label} removed from #{label}"]
            elsif edits.abandoned?(entry)
              lines << [:warn, "#{agent}: #{entry.label} was edited in #{label} since dota added it; it stays, and is yours now"]
            end
          end
        end

        # @param desired [Array<Entry>]
        # @param document [Document]
        # @param edits [Edits]
        # @param lines [Array]
        # @return [Array<Entry>] the ones that are dota's afterwards
        def settle(desired, document, edits, lines)
          added = []
          claimed = desired.select do |entry|
            if document.include?(entry)
              mine = owned.include?(entry)
              lines << [:note, "#{agent}: #{entry.label} #{mine ? "is up to date" : "was already there; dota leaves it to you"}"]
              next mine
            elsif (original = edits.standing_for(entry))
              ignored = ", without what the configuration has since changed" unless original == entry
              lines << [:warn, "#{agent}: #{entry.label} was edited in #{label} since dota added it; left as it is#{ignored}"]
            else
              added << entry
              lines << [:ok, "#{agent}: #{entry.label} added to #{label}"]
            end
            true
          end
          document.add(added)
          claimed
        end

        # @param before [String, nil]
        # @param document [Document] as it should be
        # @param created [Boolean]
        # @return [Proc, nil]
        # @raise [ConfigError] when the file cannot be written back
        def writer(before, document, created)
          return if document == Document.parse(before, label)
          return -> { delete(before) } if document.empty? && created

          text = document.to_s
          -> { replace(before, text) }
        rescue JSON::GeneratorError => e
          raise ConfigError, "#{label} holds a number JSON cannot express, so it was not changed: #{e.message}"
        end

        # @param before [String]
        # @return [void]
        def delete(before)
          unchanged!(before)
          File.delete(path)
        end

        # @param before [String, nil]
        # @param text [String]
        # @return [void]
        def replace(before, text)
          FileUtils.mkdir_p(File.dirname(path))
          mode = before ? File.stat(path).mode & 0o777 : 0o600
          SafePath.write_atomically(BackupName.free(path), before, mode:) if before
          unchanged!(before)
          SafePath.write_atomically(path, text, mode:)
        end
      end
    end
  end
end

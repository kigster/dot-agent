# frozen_string_literal: true

require "digest"
require "fileutils"

module Dot
  module Agent
    class Hooks
      # A generated plugin. The whole file is dota's, as long as it still
      # holds what dota wrote; any other file under that name is left alone.
      class PluginFile < Destination
        # @param text [String, nil] what the file should hold; nil for no file
        # @return [Change]
        # @raise [ConfigError] when the path is a link or a directory
        def plan(text)
          before = content
          return settled(before, text) if before == text
          return foreign(text) if before && !own?(before)

          verb = before ? "updated" : "generated"
          verb = "removed" unless text
          Change.new(path:, lines: [[:ok, "#{agent}: #{verb} #{label}"]], during: claiming(before, text), after: claiming(text),
                     write: -> { text ? replace(before, text) : delete(before) })
        end

        # @return [Array<String>] the file, when it is still as dota generated it
        def installed = content.then { it && own?(it) ? [label] : [] }

        # @return [Array<String>] the file, when somebody changed it
        def edited = content.then { it && !own?(it) ? [label] : [] }

        private

        # @param texts [Array<String, nil>]
        # @return [Claim, nil]
        def claiming(*texts)
          sha256 = texts.compact.map { digest(it) }
          Claim.new(agent:, sha256:) if sha256.any?
        end

        # @param text [String]
        # @return [String]
        def digest(text) = Digest::SHA256.hexdigest(text)

        # @param text [String]
        # @return [Boolean] whether dota wrote exactly this
        def own?(text) = claim ? claim.sha256.include?(digest(text)) : false

        # @param before [String, nil]
        # @param text [String, nil] the same
        # @return [Change] one that writes nothing
        def settled(before, text)
          mine = before && own?(before)
          state = mine ? "is up to date" : "was already there; dota leaves it to you"
          Change.new(path:, lines: before ? [[:note, "#{agent}: #{label} #{state}"]] : [], during: claim, after: (claiming(text) if mine), write: nil)
        end

        # @param text [String, nil]
        # @return [Change] one that writes nothing
        def foreign(text)
          line = claim ? "#{label} was edited since dota generated it" : "#{label} is there and dota did not write it"
          advice = text ? "; left as it is, move it aside to get dota's" : "; it stays, and is yours now"
          Change.new(path:, lines: [[:warn, "#{agent}: #{line}#{advice}"]], during: claim, after: (claim if text), write: nil)
        end

        # @param before [String, nil]
        # @param text [String]
        # @return [void]
        def replace(before, text)
          FileUtils.mkdir_p(File.dirname(path))
          unchanged!(before)
          SafePath.write_atomically(path, text, mode: 0o600)
        end

        # @param before [String]
        # @return [void]
        def delete(before)
          unchanged!(before)
          File.delete(path)
        end
      end
    end
  end
end

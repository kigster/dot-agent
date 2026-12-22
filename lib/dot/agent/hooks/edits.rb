# frozen_string_literal: true

module Dot
  module Agent
    class Hooks
      # Pairs each hook dota added, and no longer finds as it added it, with
      # what its user made of it: a handler that runs the same thing at the
      # same point with other settings. Such a handler stands for the hook,
      # also after the configuration changed, so nothing runs twice.
      class Edits
        # @param document [Document] the file as it is
        # @param owned [Array<Entry>] what the record says is dota's
        # @param desired [Array<Entry>] what the configuration wants there now
        def initialize(document, owned:, desired:)
          strangers = document.entries - owned - desired
          missing = owned.reject { document.include?(it) }
          @edited = pair(missing, strangers) { |entry, stranger| entry.matcher == stranger.matcher }
          @edited += pair(missing - edited, strangers)
          wanted = desired.reject { document.include?(it) }
          @standing = (wanted & edited).to_h { [it, it] }
          (wanted - edited).each { |entry| replaced_by(entry)&.then { @standing[entry] = it } }
        end

        # @param entry [Entry] one the configuration wants, and the file lacks
        # @return [Entry, nil] the hook dota added, whose edited form stands for this one
        def standing_for(entry) = standing[entry]

        # @param entry [Entry] one the configuration no longer has
        # @return [Boolean] whether its edited form is in the file and stands for nothing dota wants
        def abandoned?(entry) = edited.include?(entry) && !standing.value?(entry)

        private

        # @return [Array<Entry>] the hooks that were edited, as dota added them
        attr_reader :edited

        # @return [Hash{Entry => Entry}]
        attr_reader :standing

        # @param entries [Array<Entry>]
        # @param strangers [Array<Entry>] taken from, so each stands for one hook only
        # @yieldparam entry [Entry]
        # @yieldparam stranger [Entry]
        # @yieldreturn [Boolean] what else must be the same
        # @return [Array<Entry>] the ones that have a counterpart
        def pair(entries, strangers)
          entries.select do |entry|
            index = strangers.index { entry.variant?(it) && (!block_given? || yield(entry, it)) }
            strangers.delete_at(index) if index
          end
        end

        # @param entry [Entry]
        # @return [Entry, nil]
        def replaced_by(entry)
          free = edited.select { it.variant?(entry) } - standing.values
          free.find { it.matcher == entry.matcher } || free.first
        end
      end
    end
  end
end

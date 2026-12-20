# frozen_string_literal: true

module Dot
  module Agent
    class Copier
      # What one copy run did, counted four ways.
      # Each entry of the copy table produces one, and the run adds them up.
      #
      # @!attribute [r] copied
      #   @return [Integer] items written, or that would be under a dry run
      # @!attribute [r] existing
      #   @return [Integer] items already installed and left alone
      # @!attribute [r] skipped
      #   @return [Integer] entries with nothing to copy from
      # @!attribute [r] conflicts
      #   @return [Integer] entries refused because their target already exists
      # @!attribute [r] removed
      #   @return [Integer] items this installer copied earlier and the profile no longer installs
      Summary = Data.define(:copied, :existing, :skipped, :conflicts, :removed) do
        # @return [Summary] the run before any entry has been looked at
        def self.zero = new(copied: 0, existing: 0, skipped: 0, conflicts: 0)

        # @param copied [Integer]
        # @param existing [Integer]
        # @param skipped [Integer]
        # @param conflicts [Integer]
        # @param removed [Integer]
        def initialize(copied:, existing:, skipped:, conflicts:, removed: 0) = super

        # @param other [Summary]
        # @return [Summary] both counts added together
        def +(other)
          self.class.new(**to_h.merge(other.to_h) { |_key, mine, theirs| mine + theirs })
        end

        # @return [Boolean] whether anything that differs from its source was
        #   left as it was, which is what --overwrite would have replaced; an
        #   item already current is not
        def kept_anything? = conflicts.positive?

        # @return [String] the one-line total printed at the end of a run
        def to_s
          line = "copied #{copied}   already there #{existing}   skipped #{skipped}   conflicts #{conflicts}"
          removed.positive? ? "#{line}   removed #{removed}" : line
        end
      end
    end
  end
end

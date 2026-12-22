# frozen_string_literal: true

module Dot
  module Agent
    class Purge
      # One file, folder or link to remove, as it was when it was listed.
      #
      # @!attribute [r] item
      #   @return [AgentHomes::Item]
      # @!attribute [r] fingerprint
      #   @return [String] see {SafePath.fingerprint}
      Entry = Data.define(:item, :fingerprint) do
        # @return [String]
        def path = item.path

        # @return [String] where it goes in an agent's folder of a backup
        def relative = File.join(item.place.label, item.name)

        # @param other [String] a path
        # @return [Boolean] whether exactly what was listed is there
        def same_as?(other) = SafePath.fingerprint(other) == fingerprint
      end
    end
  end
end

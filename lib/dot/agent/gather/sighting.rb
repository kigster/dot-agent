# frozen_string_literal: true

module Dot
  module Agent
    class Gather
      # One path a skill or plugin was found at.
      #
      # @!attribute [r] path
      #   @return [String] absolute, as the agent sees it
      # @!attribute [r] real
      #   @return [String] what it is once every link is followed
      # @!attribute [r] kind
      #   @return [Symbol] :skills or :plugins
      # @!attribute [r] place
      #   @return [AgentHomes::Place]
      # @!attribute [r] folder
      #   @return [String] the agent's folder without its dot, the vendor when nothing better is known
      Sighting = Data.define(:path, :real, :kind, :place, :folder) do
        # @param homes [AgentHomes]
        # @return [Array<Sighting>] everything people put in any agent's folders
        def self.all(homes)
          homes.all.flat_map do |home|
            home.places.flat_map(&:items).flat_map(&:units).map do |item|
              new(path: utf8(item.path), real: utf8(File.realpath(item.path)), kind: item.kind, place: item.place, folder: home.label.delete_prefix("."))
            end
          end
        end

        # File names come tagged with the locale's encoding, and the inventory and the configuration are UTF-8.
        #
        # @param text [String]
        # @return [String] the same bytes
        def self.utf8(text) = text.dup.force_encoding(Encoding::UTF_8)
        private_class_method :utf8

        # @param directory [String] absolute
        # @return [Boolean] whether it is that directory or in it, by either path
        def under?(directory) = [path, real].any? { it == directory || it.start_with?("#{directory}/") }

        # A link above the home directory, or above an agent's folder outside it, does not count.
        #
        # @return [Boolean] whether this is the folder itself, and no link leads to it from here
        def original?
          base = path.start_with?("#{place.home}/") ? place.home : place.root
          real == File.join(File.realpath(base), path.delete_prefix("#{base}/"))
        end
      end
    end
  end
end

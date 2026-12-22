# frozen_string_literal: true

module Dot
  module Agent
    class Gather
      # One skill or plugin that could be copied: a real folder, however many
      # agents reach it through links.
      #
      # @!attribute [r] name
      #   @return [String] the folder's name, which it is installed under
      # @!attribute [r] kind
      #   @return [Symbol] :skills or :plugins
      # @!attribute [r] seen
      #   @return [Array<String>] every path it was found at; the real folder first when it is one of them
      # @!attribute [r] real
      #   @return [String] the folder itself
      # @!attribute [r] vendor
      #   @return [Vendor::Answer]
      # @!attribute [r] metadata
      #   @return [Metadata]
      # @!attribute [r] sha256
      #   @return [String] changes with any name or content in it; `.git` left out
      Candidate = Data.define(:name, :kind, :seen, :real, :vendor, :metadata, :sha256) do
        # @return [String] where a person knows it from
        def path = seen.first

        # @return [String] the folder it is in, which a capital letter answers for
        def directory = File.dirname(path)

        # Two of one key cannot both be installed; a case-insensitive disk holds one of `Tidy` and `tidy`.
        #
        # @return [Array]
        def key = [kind, name.downcase]
      end
    end
  end
end

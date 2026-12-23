# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # Where the profile goes, as it was found before anything was written.
      #
      # @!attribute [r] slug
      #   @return [String, nil] `owner/name` on GitHub; nil for any other address
      # @!attribute [r] remote
      #   @return [Checkout::Repository] the address to push to
      # @!attribute [r] missing
      #   @return [Boolean] whether dota has to create the repository
      # @!attribute [r] private
      #   @return [Boolean] whether it is known to be private
      # @!attribute [r] doubt
      #   @return [String, nil] why nobody can say whether it is private; nil for a repository on this machine
      # @!attribute [r] occupant
      #   @return [Occupant, nil] what the push replaces; nil when the repository is missing or blank
      Target = Data.define(:slug, :remote, :missing, :private, :doubt, :occupant) do
        # @param remote [Checkout::Repository]
        # @param slug [String, nil]
        # @param missing [Boolean]
        # @param private [Boolean]
        # @param doubt [String, nil]
        # @param occupant [Occupant, nil]
        def initialize(remote:, slug: nil, missing: false, private: false, doubt: nil, occupant: nil) = super

        # @return [Boolean] whether a profile is there already
        def profile? = occupant&.profile? || false

        # @return [String] the address, safe to print
        def display = remote.display

        # @return [Target] the same repository, now that it is there
        def created = with(missing: false, private: true)

        # @return [String, nil] the same repository on GitHub over https; nil when that is no alternative
        def over_https = ("https://github.com/#{slug}.git" if slug && !remote.location.match?(%r{\Ahttps?://}i))
      end
    end
  end
end

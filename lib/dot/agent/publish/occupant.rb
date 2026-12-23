# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # What a repository that is not blank holds.
      #
      # @!attribute [r] branch
      #   @return [String] its default branch, the one another machine clones
      # @!attribute [r] commit
      #   @return [String] where that branch is; empty when the repository has other branches only
      # @!attribute [r] problems
      #   @return [Array<String>] why it is not a profile; empty when it is one
      Occupant = Data.define(:branch, :commit, :problems) do
        # @return [Boolean]
        def profile? = problems.empty?

        # The push that replaces the branch, and only while it is still where
        # the owner was told it is.
        #
        # @return [String]
        def lease = "--force-with-lease=#{branch}:#{commit}"
      end
    end
  end
end

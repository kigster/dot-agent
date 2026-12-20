# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # What is about to be published, in the words the owner is asked to
      # confirm.
      #
      # @!attribute [r] destination
      #   @return [String] `owner/name` on GitHub, or the remote's address with credentials masked
      # @!attribute [r] github
      #   @return [Boolean] whether dota creates the repository (always private) or only pushes
      # @!attribute [r] files
      #   @return [Integer] how many files the commit holds
      # @!attribute [r] branch
      #   @return [String]
      # @!attribute [r] directory
      #   @return [String] the local profile, as the owner knows it
      Summary = Data.define(:destination, :github, :files, :branch, :directory) do
        # @return [Array<String>] one line per fact
        def lines
          [github ? "private GitHub repository #{destination}, created by dota" : "push to #{destination}; dota creates nothing there",
           "#{files} #{files == 1 ? "file" : "files"} on branch #{branch}, from #{directory}"]
        end

        # @return [String] the question for the YES/NO prompt
        def question
          github ? "Create the private repository #{destination} and push?" : "Push the profile to #{destination}?"
        end
      end
    end
  end
end

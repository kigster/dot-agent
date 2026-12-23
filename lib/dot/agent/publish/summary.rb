# frozen_string_literal: true

module Dot
  module Agent
    module Publish
      # What is about to be published, in the words printed before the push.
      #
      # @!attribute [r] destination
      #   @return [String] the address, with credentials masked
      # @!attribute [r] action
      #   @return [Symbol] `:create` (always private), `:push`, or `:overwrite`
      # @!attribute [r] files
      #   @return [Integer] how many files the commit holds
      # @!attribute [r] branch
      #   @return [String]
      # @!attribute [r] directory
      #   @return [String] the local profile, as the owner knows it
      Summary = Data.define(:destination, :action, :files, :branch, :directory) do
        # @return [Array<String>] one line per fact
        def lines
          [{ create: "private GitHub repository #{destination}, created by dota", push: "push to #{destination}, which is blank",
             overwrite: "force push to #{destination}, replacing what is there" }.fetch(action),
           "#{files} #{files == 1 ? "file" : "files"} on branch #{branch}, from #{directory}"]
        end
      end
    end
  end
end

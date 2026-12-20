# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    module Publish
      # Takes back the profile this run generated when it cannot be committed,
      # so the same command can be run again: a profile is a committed git
      # repository or nothing, as in the generator. Only what the run made is
      # removed: the directory when it did not exist, else what is inside it.
      #
      # @!attribute [r] directory
      #   @return [String] the profile
      # @!attribute [r] existed
      #   @return [Boolean] whether the directory was already there, empty, before the run
      Rollback = Data.define(:directory, :existed) do
        # @return [void]
        def call
          Checkout.shield do
            existed ? FileUtils.rm_rf(Dir.children(directory).map { File.join(directory, it) }) : FileUtils.rm_rf(directory)
          end
        end
      end
    end
  end
end

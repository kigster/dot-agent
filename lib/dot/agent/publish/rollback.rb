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
      # `rm_rf` is safe here only because of an invariant held elsewhere:
      # {Generator}'s `free!` refuses any destination that is not absent or an
      # empty directory, and it runs before the block that creates the profile,
      # so by the time a rollback can run, everything under the directory was
      # written by this run. Do not call this on a path that did not pass
      # `free!` first.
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

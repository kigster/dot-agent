# frozen_string_literal: true

module Dot
  module Agent
    module Checkout
      # The directory the profile is cloned into. It is free when nothing is
      # there or an empty directory is; anything else is somebody's work.
      #
      # @!attribute [r] path
      #   @return [String] the profile directory
      class Destination < Data.define(:path)
        # @return [Integer] how many names a refusal lists
        LISTED = 5

        # @return [void]
        # @raise [ConfigError] when anything but an empty directory is there,
        #   saying what it is and, for a git checkout, how to update it
        def free!
          return unless File.exist?(path) || File.symlink?(path)

          SafePath.reject_link!(path)
          raise ConfigError, "#{path} is a file; checkout never writes over it. Move it aside, or pass --profile DIR" unless File.directory?(path)
          return if Dir.empty?(path)

          raise ConfigError, occupied
        end

        private

        # @return [String] the refusal for a directory that holds something
        def occupied
          if File.exist?(File.join(path, ".git"))
            "#{path} is already a git checkout; update it with `git -C #{Shellwords.escape(path)} pull`. checkout never writes over it"
          else
            "#{path} already holds #{listing}; checkout never writes over it. Move it aside, or pass --profile DIR"
          end
        end

        # @return [String] the first few names in the directory
        def listing
          names = Dir.children(path).sort
          shown = names.first(LISTED).join(", ")
          names.size > LISTED ? "#{shown} and #{names.size - LISTED} more" : shown
        end
      end
    end
  end
end

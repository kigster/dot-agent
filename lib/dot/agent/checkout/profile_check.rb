# frozen_string_literal: true

module Dot
  module Agent
    module Checkout
      # Whether a cloned directory is a profile: it carries the marker file
      # and the configuration `install` reads. The names come from {Paths}, so
      # what counts as a profile is defined in one place.
      #
      # @!attribute [r] paths
      #   @return [Paths] its `profile` is the directory to check
      ProfileCheck = Data.define(:paths) do
        # @return [Array<String>] the required files that are missing, relative to the profile
        def missing
          [paths.marker, paths.config_file]
            .reject { File.file?(it) }
            .map { it.delete_prefix("#{paths.profile}/") }
        end

        # @param repository [Repository] named in the message
        # @return [void]
        # @raise [ConfigError] naming each missing file
        def verify!(repository)
          absent = missing
          return if absent.empty?

          raise ConfigError, "#{repository.display} is not a dot-agent profile: it has no #{absent.join(" and no ")}. " \
                             "Nothing was written"
        end
      end
    end
  end
end

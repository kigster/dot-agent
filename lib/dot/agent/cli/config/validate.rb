# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      module Config
        # Checks the profile's configuration, or any other file, twice: against
        # the JSON schema an editor reads, and against the installer's own checks.
        class Validate < Command
          desc "Check the profile's configuration (or FILE) against the schema and the installer's checks"

          argument :file, required: false, desc: "The file to check; defaults to the profile's configuration"

          example ["", "candidate.yml"]

          # @param file [String, nil]
          # @param profile [String, nil] a profile other than the default
          # @return [void]
          # @raise [ConfigError] when there is no valid profile, or the file breaks the schema
          def call(file: nil, profile: nil, **)
            ConfigurationCheck.call(paths: paths(profile:), reporter:, file:)
          end
        end
      end
    end
  end
end

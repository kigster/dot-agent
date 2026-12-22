# frozen_string_literal: true

module Dot
  module Agent
    # The checks of `dota config validate`, for every command that must not go
    # on with a configuration `install` would refuse: the JSON schema an editor
    # reads, then the installer's own rules.
    module ConfigurationCheck
      module_function

      # @param paths [Paths] `profile` is checked when no file is given
      # @param reporter [Reporter]
      # @param file [String, nil] any other file to check instead
      # @return [void]
      # @raise [ConfigError] when there is no valid profile, or the file breaks a rule
      def call(paths:, reporter:, file: nil)
        unless file
          Sources.new(paths:, reporter:).ready!
          file = paths.config_file
        end
        ConfigurationSchema.new(paths.config_schema).check!(file)
        Sources.validate_file(file)
        reporter.ok("#{file} is valid")
      end
    end
  end
end

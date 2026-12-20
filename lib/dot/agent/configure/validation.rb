# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # The two checks a saved configuration passes: the JSON schema an editor
      # reads, then the installer's own checks.
      class Validation
        # @param schema_path [String] the JSON schema
        # @param installer_check [#call, nil] given the file, raises ConfigError when
        #   the installer would refuse it; nil skips that check
        def initialize(schema_path:, installer_check: nil)
          @schema_path = schema_path
          @installer_check = installer_check
        end

        # @param file [String] the configuration just edited
        # @return [void]
        # @raise [ConfigError] naming the problems
        def call(file)
          ConfigurationSchema.new(schema_path).check!(file)
          installer_check&.call(file)
        end

        private

        # @return [String]
        attr_reader :schema_path

        # @return [#call, nil]
        attr_reader :installer_check
      end
    end
  end
end

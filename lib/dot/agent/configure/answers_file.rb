# frozen_string_literal: true

require "yaml"

module Dot
  module Agent
    module Configure
      # Reads a YAML file of answers: `--answers FILE`, or the profile's
      # `.dota.customizations.yml`.
      module AnswersFile
        module_function

        # @param file [String]
        # @return [Hash] the document
        # @raise [ConfigError] when it cannot be read, or is not a mapping
        def read(file)
          document = YAML.safe_load_file(file) || {}
          raise ConfigError, "#{file}: expected a mapping of answers, or a whole configuration" unless document.is_a?(Hash)

          document
        rescue Psych::Exception, SystemCallError => e
          raise ConfigError, "#{file}: #{e.message}"
        end

        # A file that lists sources or executables, or holds an agent's whole
        # entry, is a configuration someone already wrote: it is used as it
        # is, once it validates.
        #
        # @param document [Hash]
        # @return [Boolean]
        def whole_configuration?(document)
          document["sources"].is_a?(Array) || document["executables"].is_a?(Array) ||
            (document["agents"].is_a?(Array) && document["agents"].any?(Hash))
        end
      end
    end
  end
end

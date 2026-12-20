# frozen_string_literal: true

module Dot
  module Agent
    module CLI
      # Prints the configuration template, so it can be read or piped into a
      # file before anything is installed.
      class Examples < Command
        desc "Print the example configuration (configuration.example.yml)"

        example ["", "> my-configuration.yml"]

        # @return [void]
        def call(**)
          out.write(File.read(paths.example_config))
        end
      end
    end
  end
end

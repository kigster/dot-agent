# frozen_string_literal: true

module Dot
  module Agent
    module Concept
      # Loads a library when it is first needed.
      module Library
        module_function

        # Ruby's LoadError is not a StandardError, so the Launcher would let it
        # through as a backtrace.
        #
        # @param name [String] what `require` takes
        # @return [void]
        # @raise [Error] when it is not installed
        def load(name)
          require name
        rescue LoadError => e
          raise Error, "cannot load #{name} (#{e.message}); reinstall dot-agent"
        end
      end
    end
  end
end

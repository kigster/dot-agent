# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # Finds a program on PATH, the way a shell would, without running one.
      class Locator
        # @param path [String, nil] a PATH value
        def initialize(path)
          @directories = path.to_s.split(File::PATH_SEPARATOR).reject(&:empty?)
        end

        # @param program [String] a bare program name
        # @return [String, nil] the first executable file with that name, if any
        def find(program)
          directories.each do |directory|
            candidate = File.join(directory, program)
            return candidate if File.file?(candidate) && File.executable?(candidate)
          end
          nil
        end

        private

        # @return [Array<String>]
        attr_reader :directories
      end
    end
  end
end

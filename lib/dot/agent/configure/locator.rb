# frozen_string_literal: true

module Dot
  module Agent
    module Configure
      # Finds a program the way a shell would, without running it. The answer
      # is always an absolute path, so what was checked is what runs: a bare
      # name handed to the operating system again would search PATH a second
      # time, and treat an empty entry as the current directory.
      class Locator
        # @param path [String, nil] a PATH value
        def initialize(path)
          @directories = path.to_s.split(File::PATH_SEPARATOR).reject(&:empty?)
        end

        # @param program [String] a bare name, searched on PATH, or a path containing a slash
        # @return [String, nil] the absolute path of the executable file, if there is one
        # @raise [ArgumentError] when program contains a NUL byte
        def find(program)
          return executable(File.expand_path(program)) if program.include?("/")

          directories.each do |directory|
            found = executable(File.expand_path(program, directory))
            return found if found
          end
          nil
        end

        private

        # @return [Array<String>]
        attr_reader :directories

        # @param candidate [String]
        # @return [String, nil] candidate, when it is an executable file
        def executable(candidate) = (candidate if File.file?(candidate) && File.executable?(candidate))
      end
    end
  end
end

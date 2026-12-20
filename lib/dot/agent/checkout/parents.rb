# frozen_string_literal: true

require "fileutils"

module Dot
  module Agent
    module Checkout
      # The directories above the profile, created as needed. It remembers
      # which ones it made, so a checkout that fails takes those away again
      # (only if still empty) and leaves every directory that was already
      # there exactly as it was.
      class Parents
        # @param path [String] the deepest directory that must exist
        def initialize(path)
          @path = path
          @created = []
        end

        # @return [void]
        # @raise [ConfigError] when a directory cannot be created
        def create
          @created = missing
          FileUtils.mkdir_p(path)
        rescue SystemCallError => e
          remove
          raise ConfigError, "cannot create #{path}: #{e.message}"
        end

        # Removes what {#create} made, deepest first, and only what is empty.
        #
        # @return [void]
        def remove
          created.reverse_each do |dir|
            Dir.rmdir(dir)
          rescue SystemCallError
            next
          end
          @created = []
        end

        private

        # @return [String]
        attr_reader :path

        # @return [Array<String>] directories {#create} made, outermost first
        attr_reader :created

        # @return [Array<String>] the directories from path upward that do not exist yet, outermost first
        def missing
          dirs = []
          dir = path
          until File.exist?(dir) || File.symlink?(dir)
            dirs.unshift(dir)
            dir = File.dirname(dir)
          end
          dirs
        end
      end
    end
  end
end

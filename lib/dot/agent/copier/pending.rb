# frozen_string_literal: true

require "fileutils"
require "json"

module Dot
  module Agent
    class Copier
      # What the copy step was about to put into ~/.agents, noted before each
      # item is written and dropped once the install record holds it. A run
      # killed in between leaves a finished copy without its rows, and the next
      # one would take it for somebody's own.
      #
      # It is kept in the work directory, and it is not trusted: an entry only
      # says what dota would have written, so it counts only while exactly that
      # is there.
      class Pending
        # @param paths [Paths]
        # @return [String] where it is kept
        def self.path(paths) = File.join(paths.staging, "copying.json")

        # @param file [String]
        def initialize(file)
          @file = file
          @items = read
        end

        # @return [Hash{String => String}] name under ~/.agents => what it was about to hold
        attr_reader :items

        # @param name [String] such as "skills/tidy"
        # @param fingerprint [String] see {SafePath.content_fingerprint}
        # @return [void]
        def add(name, fingerprint)
          items[name] = fingerprint
          FileUtils.mkdir_p(File.dirname(file))
          SafePath.write_atomically(file, JSON.generate(items))
        end

        # @return [void]
        def clear
          items.clear
          FileUtils.rm_f(file)
        end

        private

        # @return [String]
        attr_reader :file

        # @return [Hash{String => String}] empty when the file is missing or is not one dota wrote
        def read
          found = File.file?(file) ? JSON.parse(File.read(file)) : {}
          found.is_a?(Hash) ? found.select { |name, print| SafePath.relative?(name) && print.is_a?(String) } : {}
        rescue JSON::ParserError
          {}
        end
      end
    end
  end
end

# frozen_string_literal: true

require "fileutils"
require "json"

module Dot
  module Agent
    class Hooks
      # Which hooks dota added to which file. Claude Code has no field that
      # says who an entry belongs to, so the answer is kept here, outside the
      # file, and only the record entitles dota to take an entry back.
      class Record
        # @return [Integer] the format's version
        VERSION = 1

        # @param file [String]
        # @return [Record] empty when there is no file
        # @raise [ConfigError] when the file is a link, or not a record dota wrote
        def self.load(file)
          SafePath.reject_link!(file)
          return new(file, {}) unless File.file?(file)

          data = JSON.parse(File.read(file))
          known = data.is_a?(Hash) && data["version"] == VERSION && data["files"].is_a?(Hash)
          claims = known ? data["files"].to_h { |path, claim| [path, Claim.read(path, claim)] } : { nil => nil }
          raise ConfigError, damaged(file) unless claims.values.all?

          new(file, claims)
        rescue JSON::ParserError, EncodingError
          raise ConfigError, damaged(file)
        end

        # @param file [String]
        # @return [String] the refusal, with the way out
        def self.damaged(file)
          "#{file} is not a record dota wrote, so dota cannot tell its hooks from yours; " \
            "restore it, or move it aside and delete by hand the hooks dota added"
        end
        private_class_method :damaged

        # @param file [String] where {#put} writes
        # @param files [Hash{String => Claim}]
        def initialize(file, files)
          @file = file
          @files = files
        end

        # @return [Hash{String => Claim}] absolute path => what dota added there
        attr_reader :files

        # @param path [String]
        # @return [Claim, nil]
        def claim(path) = files[path]

        # Records a claim, or forgets it when nil, and saves.
        #
        # @param path [String]
        # @param claim [Claim, nil]
        # @return [void]
        def put(path, claim)
          return if files[path] == claim

          claim ? files[path] = claim : files.delete(path)
          FileUtils.mkdir_p(File.dirname(file))
          data = { "version" => VERSION, "files" => files.sort.to_h.transform_values(&:to_record) }
          SafePath.write_atomically(file, "#{JSON.pretty_generate(data)}\n", mode: 0o600)
        end

        private

        # @return [String]
        attr_reader :file
      end
    end
  end
end

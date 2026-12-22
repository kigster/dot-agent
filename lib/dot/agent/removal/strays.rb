# frozen_string_literal: true

require "find"

module Dot
  module Agent
    class Removal
      # The files in a directory that a new clone would not give back, byte for
      # byte. It does not ask git which files matter, so whatever keeps one out
      # of `git status` (an ignore rule, a clean filter, a flag in the index, a
      # repository inside the repository) makes no difference. Empty folders
      # and permissions hold no text, and do not count.
      #
      # @example
      #   Dot::Agent::Removal::Strays.new(directory: profile, clone:).call # => ["context/token.md"]
      class Strays
        # @param directory [String]
        # @param clone [FreshClone]
        def initialize(directory:, clone:)
          @directory = File.realpath(directory)
          @clone = clone
        end

        # @return [Array<String>] their paths, relative to the directory; a repository inside it is one path, with a `/`
        # @raise [ConfigError] when a file or folder cannot be read
        def call
          found = []
          Find.find(directory, ignore_error: false) do |path|
            next if path == directory

            relative = path.delete_prefix("#{directory}/")
            Find.prune if relative == ".git"
            if repository?(path)
              found << "#{relative}/"
              Find.prune
            end
            found << relative unless folder?(path) || clone.gives_back?(relative, path)
          end
          found.sort
        rescue SystemCallError => e
          raise ConfigError, "could not read all of #{directory}: #{e.message}"
        end

        private

        # @return [String]
        attr_reader :directory

        # @return [FreshClone]
        attr_reader :clone

        # @param path [String]
        # @return [Boolean]
        def folder?(path) = File.lstat(path).directory?

        # @param path [String]
        # @return [Boolean] whether it is a folder with a `.git` of its own, a submodule's included
        def repository?(path) = folder?(path) && (File.exist?(File.join(path, ".git")) || File.symlink?(File.join(path, ".git")))
      end
    end
  end
end
